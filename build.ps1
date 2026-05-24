# build.ps1 —— Windows 一键构建脚本
# 用法：在项目根目录下执行 .\build.ps1
# 可选参数：-BuildType Release|Debug（默认 Release）

param(
    [string]$BuildType = "Release",
    [string]$Generator = "Visual Studio 17 2022"
)

$ErrorActionPreference = "Stop"
$ProjectDir = $PSScriptRoot
$BuildDir   = Join-Path $ProjectDir "build"

Write-Host ""
Write-Host "=======================================" -ForegroundColor Cyan
Write-Host "  Vulkan Ray Tracing - Build Script" -ForegroundColor Cyan
Write-Host "  Config : $BuildType" -ForegroundColor Cyan
Write-Host "=======================================" -ForegroundColor Cyan
Write-Host ""

# ── 检查 CMake ──────────────────────────────────────────
if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) {
    Write-Error "CMake not found. Please install CMake >= 3.29."
    exit 1
}

# ── 检查 Vulkan SDK ─────────────────────────────────────
if (-not $env:VULKAN_SDK) {
    Write-Warning "VULKAN_SDK environment variable not set."
    Write-Warning "Please install Vulkan SDK >= 1.4.335 from https://vulkan.lunarg.com/"
}

# ── 检查资源文件 ─────────────────────────────────────────
$ObjFile = Join-Path $ProjectDir "models\plant_on_table.obj"
if (-not (Test-Path $ObjFile)) {
    Write-Warning ""
    Write-Warning "  Missing: models\plant_on_table.obj"
    Write-Warning "  The program will not run without this file."
    Write-Warning "  Download from: https://github.com/Overv/VulkanTutorial (assets/)"
    Write-Warning ""
}

# ── CMake 配置 ───────────────────────────────────────────
Write-Host "Configuring with CMake..." -ForegroundColor Yellow
cmake -S $ProjectDir -B $BuildDir -G $Generator -A x64
if ($LASTEXITCODE -ne 0) { Write-Error "CMake configure failed."; exit 1 }

# ── CMake 编译 ───────────────────────────────────────────
Write-Host ""
Write-Host "Building ($BuildType)..." -ForegroundColor Yellow
cmake --build $BuildDir --config $BuildType
if ($LASTEXITCODE -ne 0) { Write-Error "Build failed."; exit 1 }

Write-Host ""
Write-Host "Build successful!" -ForegroundColor Green
Write-Host "Executable: $BuildDir\$BuildType\VulkanRayTracing.exe" -ForegroundColor Green
Write-Host ""
