@echo off
setlocal EnableDelayedExpansion
set "ROOT=%~dp0"
set "BACKEND_DIR=%ROOT%ai-project-back-end"
set "FRONTEND_DIR=%ROOT%ai-project_front_end"

if not exist "%BACKEND_DIR%\" (
  echo ERROR: Backend directory not found: %BACKEND_DIR%
  exit /b 1
)

if not exist "%FRONTEND_DIR%\" (
  echo ERROR: Frontend directory not found: %FRONTEND_DIR%
  exit /b 1
)

where python >nul 2>nul || (
  echo ERROR: python not found in PATH
  exit /b 1
)

where npm >nul 2>nul || (
  echo ERROR: npm not found in PATH
  exit /b 1
)

where docker >nul 2>nul || (
  echo ERROR: docker not found in PATH
  exit /b 1
)

echo.
echo ==========================================================
echo [System] Starting AI Project - Dev Mode
echo [System] Backend:  http://127.0.0.1:8000
echo [System] Frontend: http://127.0.0.1:5173
echo ==========================================================
echo.

docker context use default >nul 2>nul
docker info >nul 2>nul
if errorlevel 1 (
  set "DOCKER_DESKTOP=%ProgramFiles%\Docker\Docker\Docker Desktop.exe"
  if exist "!DOCKER_DESKTOP!" (
    start "" "!DOCKER_DESKTOP!" --unattended
  )
  echo [System] Waiting for Docker daemon...
  for /L %%i in (1,1,60) do (
    docker info >nul 2>nul
    if not errorlevel 1 goto docker_ready
    timeout /t 2 /nobreak >nul
  )
  echo ERROR: Docker daemon not ready. Please start Docker Desktop, then retry.
  exit /b 1
)
:docker_ready

call :start_postgres || exit /b 1
call :wait_postgres 60 || exit /b 1
call :ensure_backend_venv || exit /b 1
call :start_backend
call :wait_port 8000 60
call :ensure_frontend_deps || exit /b 1
call :start_frontend

endlocal
exit /b 0

:wait_postgres
set "MAX=%~1"
set "READY="
echo [DB] Waiting for postgres on 127.0.0.1:5432 ...
for /L %%i in (1,1,%MAX%) do (
  docker exec ai-test-platform-postgres pg_isready -U postgres -d ai_test_platform >nul 2>nul
  if not errorlevel 1 (
    set "READY=1"
    goto pg_ready
  )
  timeout /t 2 /nobreak >nul
)
:pg_ready
if defined READY (
  echo [DB] Ready
  exit /b 0
)
echo ERROR: Postgres not ready. Please check docker logs: docker logs ai-test-platform-postgres
exit /b 1

:start_postgres
set "NET=ai-test-platform-net"
docker network inspect "%NET%" >nul 2>nul || docker network create "%NET%" >nul

for /f "usebackq delims=" %%A in (`docker ps -q -f "name=^ai-test-platform-postgres$"`) do set "PG_RUNNING=1"
if defined PG_RUNNING exit /b 0

for /f "usebackq delims=" %%A in (`docker ps -aq -f "name=^ai-test-platform-postgres$"`) do set "PG_EXISTS=1"
if defined PG_EXISTS docker rm -f ai-test-platform-postgres >nul 2>nul

docker run -d --name ai-test-platform-postgres --network "%NET%" -e POSTGRES_USER=postgres -e POSTGRES_PASSWORD=123456 -e POSTGRES_DB=ai_test_platform -p 5432:5432 postgres:16 >nul
if errorlevel 1 (
  echo ERROR: Failed to start postgres container
  exit /b 1
)
exit /b 0

:ensure_backend_venv
if exist "%BACKEND_DIR%\.venv\Scripts\python.exe" (
  "%BACKEND_DIR%\.venv\Scripts\python.exe" -c "import uvicorn" >nul 2>nul
  if not errorlevel 1 (
    set "BACKEND_PY=%BACKEND_DIR%\.venv\Scripts\python.exe"
    exit /b 0
  )
)

pushd "%BACKEND_DIR%"
python -m venv .venv || (popd & exit /b 1)
".venv\Scripts\python.exe" -m pip install -U pip setuptools wheel || (popd & exit /b 1)
".venv\Scripts\python.exe" -m pip install -r requirements.txt || (popd & exit /b 1)
popd

set "BACKEND_PY=%BACKEND_DIR%\.venv\Scripts\python.exe"
exit /b 0

:start_backend
echo [Backend] Starting on 127.0.0.1:8000 ...
start "" /b cmd /c "cd /d ""%BACKEND_DIR%"" && set ""ENV=local"" && set ""DATABASE_URL=postgresql+asyncpg://postgres:123456@127.0.0.1:5432/ai_test_platform"" && set ""JWT_SECRET_KEY=dev_secret_change_me_please_32chars_min_123456"" && set ""LLM_API_KEY="" && ""%BACKEND_PY%"" -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000 --log-level info"
exit /b 0

:wait_port
set "PORT=%~1"
set "MAX=%~2"
set "READY="
echo [Backend] Waiting for 127.0.0.1:%PORT% ...
for /L %%i in (1,1,%MAX%) do (
  powershell -NoProfile -Command "if ((Test-NetConnection -ComputerName 127.0.0.1 -Port %PORT%).TcpTestSucceeded) { exit 0 } else { exit 1 }" >nul 2>nul
  if not errorlevel 1 (
    set "READY=1"
    goto port_ready
  )
  timeout /t 1 /nobreak >nul
)
:port_ready
if defined READY (
  echo [Backend] Ready on 127.0.0.1:%PORT%
) else (
  echo [Backend] Warning: 127.0.0.1:%PORT% not ready, continuing...
)
exit /b 0

:ensure_frontend_deps
if exist "%FRONTEND_DIR%\node_modules\.bin\vite.cmd" exit /b 0
pushd "%FRONTEND_DIR%"
npm ci || (popd & exit /b 1)
popd
exit /b 0

:start_frontend
echo.
echo [Frontend] Starting on 127.0.0.1:5173 ...
cd /d "%FRONTEND_DIR%"
set "VITE_API_BASE_URL=http://127.0.0.1:8000"
call "node_modules\.bin\vite.cmd" --host 127.0.0.1 --port 5173
exit /b 0
