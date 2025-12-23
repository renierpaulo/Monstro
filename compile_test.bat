@echo off
set "CUDA_PATH_V12_6=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.6\bin\nvcc.exe"
set "CUDA_PATH_V12_5=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.5\bin\nvcc.exe"
set "CUDA_PATH_V12_4=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.4\bin\nvcc.exe"
set "CUDA_PATH_V12_3=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.3\bin\nvcc.exe"
set "CUDA_PATH_V12_2=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.2\bin\nvcc.exe"
set "CUDA_PATH_V12_1=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.1\bin\nvcc.exe"
set "CUDA_PATH_V12_0=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.0\bin\nvcc.exe"
set "CUDA_PATH_V11_8=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v11.8\bin\nvcc.exe"

if exist "%CUDA_PATH_V12_6%" set COMPILER="%CUDA_PATH_V12_6%" & goto FOUND
if exist "%CUDA_PATH_V12_5%" set COMPILER="%CUDA_PATH_V12_5%" & goto FOUND
if exist "%CUDA_PATH_V12_4%" set COMPILER="%CUDA_PATH_V12_4%" & goto FOUND
if exist "%CUDA_PATH_V12_3%" set COMPILER="%CUDA_PATH_V12_3%" & goto FOUND
if exist "%CUDA_PATH_V12_2%" set COMPILER="%CUDA_PATH_V12_2%" & goto FOUND
if exist "%CUDA_PATH_V12_1%" set COMPILER="%CUDA_PATH_V12_1%" & goto FOUND
if exist "%CUDA_PATH_V12_0%" set COMPILER="%CUDA_PATH_V12_0%" & goto FOUND
if exist "%CUDA_PATH_V11_8%" set COMPILER="%CUDA_PATH_V11_8%" & goto FOUND

echo NVCC not found in common locations.
exit /b 1

:FOUND
echo Found NVCC at %COMPILER%
%COMPILER% test_batch_inversion.cu -o test_batch_inversion.exe -arch=sm_89
if %errorlevel% neq 0 (
    echo Compilation failed!
    exit /b %errorlevel%
)
echo Compilation successful.
test_batch_inversion.exe
