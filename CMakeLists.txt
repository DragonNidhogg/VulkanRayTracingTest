cmake_minimum_required(VERSION 3.29)
project(VulkanRayTracing VERSION 1.0 LANGUAGES CXX)

# ── C++ 标准 ──────────────────────────────────────────────
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# ── CMake 查找模块路径 ────────────────────────────────────
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")

# ── 依赖查找 ──────────────────────────────────────────────
find_package(glfw3      REQUIRED)
find_package(glm        REQUIRED)
find_package(Vulkan     1.4.335 REQUIRED)   # 需要 Vulkan SDK >= 1.4.335（含 Ray Query）
find_package(tinyobjloader REQUIRED)
find_package(stb        REQUIRED)

set(STB_INCLUDEDIR ${stb_INCLUDE_DIRS})

# ── Vulkan C++ 封装（vulkan.hpp RAII 版本）────────────────
add_library(VulkanCppModule INTERFACE)
add_library(Vulkan::cppm ALIAS VulkanCppModule)
target_link_libraries(VulkanCppModule INTERFACE Vulkan::Vulkan)
target_compile_definitions(VulkanCppModule INTERFACE
    VULKAN_HPP_DISPATCH_LOADER_DYNAMIC=1
    VULKAN_HPP_NO_STRUCT_CONSTRUCTORS=1     # 启用 C++20 指定初始化器
)

# ── 着色器编译 ────────────────────────────────────────────
# 查找 slangc 编译器（随 Vulkan SDK 附带）
find_program(SLANGC_EXECUTABLE slangc
    HINTS $ENV{VULKAN_SDK}/bin
    REQUIRED
)

set(SHADERS_DIR "${CMAKE_BINARY_DIR}/shaders")
set(SLANG_SOURCE "${CMAKE_SOURCE_DIR}/shaders/38_ray_tracing.slang")
set(SLANG_OUTPUT "${SHADERS_DIR}/slang.spv")

add_custom_command(
    OUTPUT  "${SHADERS_DIR}"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${SHADERS_DIR}"
)
add_custom_command(
    OUTPUT  "${SLANG_OUTPUT}"
    COMMAND ${SLANGC_EXECUTABLE}
            "${SLANG_SOURCE}"
            -target spirv
            -profile spirv_1_4+spvRayQueryKHR   # Ray Query 扩展
            -emit-spirv-directly
            -fvk-use-entrypoint-name
            -entry vertMain
            -entry fragMain
            -o slang.spv
    WORKING_DIRECTORY "${SHADERS_DIR}"
    DEPENDS "${SHADERS_DIR}" "${SLANG_SOURCE}"
    COMMENT "Compiling Slang shader -> slang.spv"
    VERBATIM
)
add_custom_target(shader_target DEPENDS "${SLANG_OUTPUT}")

# ── 可执行文件 ────────────────────────────────────────────
add_executable(VulkanRayTracing main.cpp)

add_dependencies(VulkanRayTracing shader_target)

target_include_directories(VulkanRayTracing PRIVATE
    ${STB_INCLUDEDIR}
)

target_link_libraries(VulkanRayTracing PRIVATE
    Vulkan::cppm
    glfw
    glm::glm
    tinyobjloader::tinyobjloader
)

target_compile_definitions(VulkanRayTracing PRIVATE
    # 把 VK_ERROR_OUT_OF_DATE_KHR 视为成功码（方便交换链重建）
    VULKAN_HPP_HANDLE_ERROR_OUT_OF_DATE_AS_SUCCESS
)

# ── 运行时资源：把模型和纹理复制到可执行文件旁边 ──────────
set(RUNTIME_DIR "${CMAKE_BINARY_DIR}")

# 模型文件（.obj .mtl）——大文件通过 Git LFS 或手动下载
add_custom_command(TARGET VulkanRayTracing POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory "${RUNTIME_DIR}/models"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
        "${CMAKE_SOURCE_DIR}/models/plant_on_table.mtl"
        "${RUNTIME_DIR}/models/plant_on_table.mtl"
    COMMENT "Copying MTL file"
)

# 如果 .obj 存在则复制（大文件可能用 LFS 或手动放置）
if(EXISTS "${CMAKE_SOURCE_DIR}/models/plant_on_table.obj")
    add_custom_command(TARGET VulkanRayTracing POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${CMAKE_SOURCE_DIR}/models/plant_on_table.obj"
            "${RUNTIME_DIR}/models/plant_on_table.obj"
        COMMENT "Copying OBJ model"
    )
endif()

# 纹理文件（同样可能用 LFS）
set(TEXTURE_NAMES
    nettle_plant_diff_4k.png
    potted_plant_02_pot_diff_1k.png
    wooden_picnic_table_bottom_diff_1k.png
    wooden_picnic_table_top_diff_1k.png
)
foreach(TEX ${TEXTURE_NAMES})
    set(TEX_SRC "${CMAKE_SOURCE_DIR}/textures/plant_on_table_textures/${TEX}")
    if(EXISTS "${TEX_SRC}")
        add_custom_command(TARGET VulkanRayTracing POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory
                "${RUNTIME_DIR}/textures/plant_on_table_textures"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${TEX_SRC}"
                "${RUNTIME_DIR}/textures/plant_on_table_textures/${TEX}"
            COMMENT "Copying texture: ${TEX}"
        )
    endif()
endforeach()

# ── MSVC 工作目录设置（调试时能找到资源）─────────────────
if(WIN32 AND "${CMAKE_GENERATOR}" MATCHES "Visual Studio.*")
    set_target_properties(VulkanRayTracing PROPERTIES
        VS_DEBUGGER_WORKING_DIRECTORY "${CMAKE_BINARY_DIR}"
    )
endif()

# ── 输出信息 ──────────────────────────────────────────────
message(STATUS "==============================================")
message(STATUS "  Vulkan Ray Tracing")
message(STATUS "  Vulkan SDK : ${Vulkan_VERSION}")
message(STATUS "  slangc     : ${SLANGC_EXECUTABLE}")
message(STATUS "  Build type : ${CMAKE_BUILD_TYPE}")
message(STATUS "==============================================")
