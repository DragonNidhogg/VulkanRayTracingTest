# build.ps1 —— Windows 一键构建脚本
# 用法：在项目根目录下执行 .\build.ps1
# 可选参数：-BuildType Release|Debug（默认 Release）

param(
    [string]$BuildType = "Release",
    [string]$Generator = ""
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
    Write-Warning ""
}

# ── CMake 配置 ───────────────────────────────────────────
Write-Host "Configuring with CMake..." -ForegroundColor Yellow

$CMakeArgs = @("-S", $ProjectDir, "-B", $BuildDir)

# 自动检测并应用本地 vcpkg 工具链以加载 glfw3, glm, tinyobjloader 等依赖包
$VcpkgToolchain = "E:/LearnVulkan/vcpkg/scripts/buildsystems/vcpkg.cmake"
if (Test-Path $VcpkgToolchain) {
    Write-Host "Found vcpkg toolchain! Applying: $VcpkgToolchain" -ForegroundColor Gray
    $CMakeArgs += "-DCMAKE_TOOLCHAIN_FILE=$VcpkgToolchain"
}

if ($Generator) {
    $CMakeArgs += @("-G", $Generator, "-A", "x64")
}

cmake $CMakeArgs
if ($LASTEXITCODE -ne 0) { Write-Error "CMake configure failed."; exit 1 }

# ── CMake 编译 ───────────────────────────────────────────
Write-Host ""
Write-Host "Building ($BuildType)..." -ForegroundColor Yellow
cmake --build $BuildDir --config $BuildType
if ($LASTEXITCODE -ne 0) { Write-Error "Build failed."; exit 1 }

Write-Host ""
Write-Host "Build successful!" -ForegroundColor Green
$ExePath = Join-Path $BuildDir "$BuildType\VulkanRayTracing.exe"
Write-Host "Executable: $ExePath" -ForegroundColor Green

# ── 自动运行程序 ─────────────────────────────────────────
if (Test-Path $ExePath) {
    Write-Host "Starting VulkanRayTracing.exe..." -ForegroundColor Cyan
    # 使用 Start-Process 并在 build 文件夹下运行，以确保模型和贴图等资源文件能被正确加载
    Start-Process -FilePath $ExePath -WorkingDirectory $BuildDir
}
Write-Host ""
