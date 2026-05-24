# Vulkan Ray Tracing

基于 [Vulkan Tutorial](https://vulkan-tutorial.com) 第38章的光线追踪渲染示例。  
使用 **Ray Query** 在普通光栅化管线的 Fragment Shader 中实现**实时阴影**与**反射**效果。

---

## 效果预览

| 功能 | 说明 |
|------|------|
| 光栅化渲染 | Dynamic Rendering（无 RenderPass 对象） |
| 实时阴影 | Ray Query 向光源发射阴影光线 |
| 反射 | Ray Query 向反射方向发射反射光线 |
| Bindless 纹理 | 所有材质纹理一次绑定，着色器按索引访问 |
| 多子网格 | OBJ 模型含多个材质，分别构建 BLAS |

---

## 依赖环境

| 依赖 | 版本要求 | 说明 |
|------|----------|------|
| [Vulkan SDK](https://vulkan.lunarg.com/sdk/home) | ≥ 1.4.335 | 含 `slangc` 编译器 |
| [CMake](https://cmake.org/download/) | ≥ 3.29 | 构建系统 |
| [GLFW](https://www.glfw.org/) | 3.x | 窗口和输入 |
| [GLM](https://github.com/g-truc/glm) | 任意 | 数学库 |
| [tinyobjloader](https://github.com/tinyobjloader/tinyobjloader) | 任意 | OBJ 模型加载 |
| [stb](https://github.com/nothings/stb) | 任意 | 图像加载（stb_image.h） |

> **GPU 要求**：支持 `VK_KHR_ray_query` 和 `VK_KHR_acceleration_structure` 扩展  
> （NVIDIA RTX 系列、AMD RX 6000+、Intel Arc 系列均支持）

---

## 项目结构

```
vulkan-ray-tracing/
├── main.cpp                        # 主程序（C++20，~2000行）
├── CMakeLists.txt                  # CMake 构建配置
├── .gitignore
├── shaders/
│   ├── 38_ray_tracing.slang        # 主着色器（顶点 + 片元 + 光追）
│   ├── 38_ray_tracing.vert         # 备用 GLSL 顶点着色器
│   ├── 38_ray_tracing.frag         # 备用 GLSL 片元着色器
│   └── 38_ray_tracing_complete.slang  # 带完整注释的 Slang 版本
├── cmake/
│   ├── FindVulkan.cmake
│   ├── FindVulkanHpp.cmake
│   ├── Findglm.cmake
│   ├── Findstb.cmake
│   └── Findtinyobjloader.cmake
├── models/
│   ├── plant_on_table.mtl          # 材质文件（已入库）
│   └── plant_on_table.obj          # ⚠ 大文件，见下方说明
└── textures/
    └── plant_on_table_textures/
        ├── nettle_plant_diff_4k.png              # ⚠ 大文件
        ├── potted_plant_02_pot_diff_1k.png       # ⚠ 大文件
        ├── wooden_picnic_table_bottom_diff_1k.png # ⚠ 大文件
        └── wooden_picnic_table_top_diff_1k.png   # ⚠ 大文件
```

---

## 获取大文件资源

`.obj` 模型（6.5 MB）和纹理（共 ~23 MB）因体积过大未入库。  
从以下途径获取后，放入对应目录：

**方法 A：从 Vulkan Tutorial 官方仓库下载**
```
https://github.com/Overv/VulkanTutorial
assets/ 目录下的 plant_on_table.obj / plant_on_table_textures/
```

**方法 B：使用 Git LFS（如果仓库启用了 LFS）**
```bash
git lfs pull
```

---

## 构建步骤

### Windows（推荐：Visual Studio 2022 + CMake GUI）

```powershell
# 1. 克隆仓库
git clone https://github.com/your-username/vulkan-ray-tracing.git
cd vulkan-ray-tracing

# 2. 放置大文件资源（见上方说明）

# 3. 配置
cmake -S . -B build -G "Visual Studio 17 2022" -A x64

# 4. 编译（Release 模式）
cmake --build build --config Release

# 5. 运行（可执行文件在 build/ 下）
.\build\Release\VulkanRayTracing.exe
```

### Windows（命令行 + Ninja）

```powershell
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
.\build\VulkanRayTracing.exe
```

### Linux / macOS

```bash
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j$(nproc)
./build/VulkanRayTracing
```

---

## 着色器编译

构建时 CMake 会**自动调用 `slangc`** 编译 Slang 着色器。  
也可以手动编译：

```bash
# 需要 Vulkan SDK 中的 slangc
slangc shaders/38_ray_tracing.slang \
    -target spirv \
    -profile spirv_1_4+spvRayQueryKHR \
    -emit-spirv-directly \
    -fvk-use-entrypoint-name \
    -entry vertMain \
    -entry fragMain \
    -o build/shaders/slang.spv
```

---

## 技术要点

### 渲染架构
- **Dynamic Rendering**（Vulkan 1.3）：无需预先创建 `VkRenderPass` 和 `VkFramebuffer`
- **RAII 封装**：全程使用 `vk::raii::*`，无需手动调用 `vkDestroy*`
- **Synchronization2**：使用 `pipelineBarrier2` 和 `ImageMemoryBarrier2`

### 光线追踪
- **Ray Query**（非管线光追）：在 Fragment Shader 中直接调用 `RayQuery`
- **BLAS**：每个子网格一个底层加速结构
- **TLAS**：每帧更新变换矩阵（模型旋转）
- **Alpha Cut**：树叶等透明几何体在 `rq.Proceed()` 循环中处理

### Bindless 纹理
- 所有材质纹理装入 `Texture2D[]` 数组一次绑定
- `push_constant` 传递 `materialIndex` 到着色器
- 启用 `VK_DESCRIPTOR_BINDING_VARIABLE_DESCRIPTOR_COUNT_BIT`

---

## 参考资料

- [Vulkan Tutorial - Ray Tracing](https://vulkan-tutorial.com)
- [Vulkan Spec - VK_KHR_ray_query](https://registry.khronos.org/vulkan/specs/latest/man/html/VK_KHR_ray_query.html)
- [Slang Shader Language](https://shader-slang.com/)
- [Vulkan-Hpp (RAII)](https://github.com/KhronosGroup/Vulkan-Hpp)

---

## License

本项目代码基于 [Vulkan Tutorial](https://vulkan-tutorial.com) 示例代码，遵循原项目 CC0 1.0 许可证。
