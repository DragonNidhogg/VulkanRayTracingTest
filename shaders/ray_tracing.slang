struct VSInput {
    float3 inPosition;
    float3 inColor;
    float2 inTexCoord;
    float3 inNormal;
};

struct UniformBuffer {
    float4x4 model;
    float4x4 view;
    float4x4 proj;
    float3   cameraPos;
};
[[vk::binding(0,0)]]
ConstantBuffer<UniformBuffer> ubo;

// TASK05: Acceleration structure binding
[[vk::binding(1,0)]]
RaytracingAccelerationStructure accelerationStructure;

[[vk::binding(2,0)]]
StructuredBuffer<uint> indexBuffer;

[[vk::binding(3,0)]]
StructuredBuffer<float2> uvBuffer;

// TASK09: Instance look-up table
struct InstanceLUT {
    uint materialID;
    uint indexBufferOffset;
};
[[vk::binding(4,0)]]
StructuredBuffer<InstanceLUT> instanceLUTBuffer;

struct VSOutput
{
    float4 pos : SV_Position;
    float3 fragColor;
    float2 fragTexCoord;
    float3 fragNormal;
    float3 worldPos;
};

[shader("vertex")]
VSOutput vertMain(VSInput input) {
    VSOutput output;
    output.pos = mul(ubo.proj, mul(ubo.view, mul(ubo.model, float4(input.inPosition, 1.0))));
    output.fragColor = input.inColor;
    output.fragTexCoord = input.inTexCoord;
    output.fragNormal = input.inNormal;
    output.worldPos = mul(ubo.model, float4(input.inPosition, 1.0)).xyz;
    return output;
}

// TASK09: Bindless resources
[[vk::binding(0,1)]]
SamplerState textureSampler;

[[vk::binding(1,1)]]
Texture2D<float4> textures[];

// TASK11
struct PushConstant {
    uint materialIndex;
    uint reflective;
    uint skyboxIndex;
};
[push_constant]
PushConstant pc;

static const float3 lightDir = float3(-6.0, 0.0, 6.0);

// Small epsilon to avoid self-intersection
static const float EPSILON = 0.01;

float2 intersection_uv(uint instanceID, uint primIndex, float2 barycentrics) {
    uint indexOffset = instanceLUTBuffer[NonUniformResourceIndex(instanceID)].indexBufferOffset;

    uint i0 = indexBuffer[indexOffset + (primIndex * 3 + 0)];
    uint i1 = indexBuffer[indexOffset + (primIndex * 3 + 1)];
    uint i2 = indexBuffer[indexOffset + (primIndex * 3 + 2)];

    float2 uv0 = uvBuffer[i0];
    float2 uv1 = uvBuffer[i1];
    float2 uv2 = uvBuffer[i2];

    float w0 = 1.0 - barycentrics.x - barycentrics.y;
    float w1 = barycentrics.x;
    float w2 = barycentrics.y;

    return w0 * uv0 + w1 * uv1 + w2 * uv2;
}

struct PBRMaterial {
    float3 albedo;     // 基础反射色（贴图颜色）
    float roughness;   // 粗糙度：0.0 (光滑镜面) - 1.0 (完全漫反射)
    float metallic;    // 金属度：0.0 (木头/叶片) - 1.0 (纯金属)
};

PBRMaterial get_pbr_material(float4 baseColor) {
    PBRMaterial mat;
    mat.albedo = baseColor.rgb;
    
    if (pc.reflective > 0) {
        // 1. 桌面 (木质高反光表面)
        mat.roughness = 0.20; // 较光滑
        mat.metallic = 0.0;  // 绝缘体（木头）
    } 
    else if (pc.materialIndex == 3) {
        // 2. 野餐桌底座支架 (铁艺架子)
        mat.roughness = 0.40; // 粗糙铸铁
        mat.metallic = 0.85; // 高金属度
    } 
    else if (pc.materialIndex == 2) {
        // 3. 花盆 (陶土/陶瓷)
        mat.roughness = 0.50; // 中等粗糙
        mat.metallic = 0.0;  // 绝缘体
    } 
    else {
        // 4. 植物叶片 (有机体)
        mat.roughness = 0.65; // 偏粗糙漫反射
        mat.metallic = 0.0;  // 绝缘体
    }
    return mat;
}

// 🔴 D 项：GGX 法线分布函数 (Normal Distribution Function)
float D_GGX(float3 N, float3 H, float roughness) {
    float a = roughness * roughness; // α = roughness^2 (迪士尼物理材质定义)
    float a2 = a * a;                // α^2
    
    float NdotH = max(dot(N, H), 0.0); // N · H (限制在 0 以上)
    float NdotH2 = NdotH * NdotH;      // (N · H)^2
    
    float nom = a2;                    // 分子：α^2
    
    // 分母大括号内：(N · H)^2 * (α^2 - 1) + 1
    float denom = (NdotH2 * (a2 - 1.0) + 1.0); 
    
    // 最终分母：π * { (N · H)^2 * (α^2 - 1) + 1 }^2
    denom = 3.14159265359 * denom * denom; 
    
    return nom / max(denom, 0.000001); // 除法，max 保证分母不为 0
}

// 🟢 F 项：Fresnel-Schlick 菲涅尔近似
float3 F_Schlick(float cosTheta, float3 F0) {
    // cosTheta 对应公式中的 H · V
    // clamp 将其剪裁在 [0, 1] 保证数学安全
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

// 🔵 G 项：Smith 几何自遮挡函数
float GeometrySchlickGGX(float NdotV, float roughness) {
    float r = (roughness + 1.0);
    float k = (r * r) / 8.0;                  // k = (roughness + 1)^2 / 8
    
    float nom = NdotV;                         // 分子：N · V
    float denom = NdotV * (1.0 - k) + k;       // 分母：(N · V) * (1 - k) + k
    
    return nom / denom;
}

float GeometrySmith(float3 N, float3 V, float3 L, float roughness) {
    float NdotV = max(dot(N, V), 0.0);        // N · V
    float NdotL = max(dot(N, L), 0.0);        // N · L
    
    float ggx1 = GeometrySchlickGGX(NdotV, roughness); // G_1(N, V)
    float ggx2 = GeometrySchlickGGX(NdotL, roughness); // G_1(N, L)
    
    return ggx1 * ggx2;                       // 两者相乘得到 G
}

// 🔍 物理正确的镜面/天空盒反射颜色提取
float3 get_reflection_color(float3 P, float3 N, float3 V) {
    float3 R = reflect(-V, N);

    RayDesc reflectionRayDesc;
    reflectionRayDesc.Origin = P + N * EPSILON; // 沿法线方向偏移以防反射自交（Acne）
    reflectionRayDesc.Direction = R;
    reflectionRayDesc.TMin = 0.0;
    reflectionRayDesc.TMax = 1e4;

    // Initialize a ray query for reflections
    RayQuery<RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES> rq;
    let rayFlags = RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES;

    rq.TraceRayInline(accelerationStructure, rayFlags, 0xFF, reflectionRayDesc);

    while (rq.Proceed())
    {
        uint instanceID = rq.CandidateRayInstanceCustomIndex();
        uint primIndex = rq.CandidatePrimitiveIndex();

        float2 uv = intersection_uv(instanceID, primIndex, rq.CandidateTriangleBarycentrics());

        uint materialID = instanceLUTBuffer[NonUniformResourceIndex(instanceID)].materialID;
        float4 intersectionColor = textures[NonUniformResourceIndex(materialID)].SampleLevel(textureSampler, uv, 0);

        if (intersectionColor.a < 0.5) {
            // If the triangle is transparent, we continue to trace
            // to find the next opaque triangle.
        } else {
            // If we hit an opaque triangle, we stop tracing.
            rq.CommitNonOpaqueTriangleHit();
        }
    }

    bool hit = (rq.CommittedStatus() == COMMITTED_TRIANGLE_HIT);

    if (hit)
    {
        uint instanceID = rq.CommittedRayInstanceCustomIndex();
        uint primIndex = rq.CommittedPrimitiveIndex();

        float2 uv = intersection_uv(instanceID, primIndex, rq.CommittedTriangleBarycentrics());

        uint materialID = instanceLUTBuffer[NonUniformResourceIndex(instanceID)].materialID;
        float4 intersectionColor = textures[NonUniformResourceIndex(materialID)].SampleLevel(textureSampler, uv, 0);

        return intersectionColor.rgb;
    }
    else
    {
        // Sample spherical environment skybox if reflection ray misses all geometry
        float3 dir = normalize(R);
        float theta = atan2(dir.z, dir.x);
        float phi = asin(dir.y);
        float u = 0.5 + theta / (2.0 * 3.14159265359);
        float v = 0.5 - phi / 3.14159265359;
        float4 skyColor = textures[NonUniformResourceIndex(pc.skyboxIndex)].SampleLevel(textureSampler, float2(u, v), 0);
        return skyColor.rgb;
    }
}

uint pcg_hash(uint input) {
    uint state = input * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

float rand_float(inout uint seed) {
    seed = pcg_hash(seed);
    return float(seed) / 4294967296.0;
}

float calculate_shadow(float3 P, float3 N, inout uint seed)
{
    float3 L = normalize(lightDir);
    float3 UP = abs(L.z) < 0.999 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0);
    float3 Tangent = normalize(cross(UP, L));
    float3 Bitangent = cross(L, Tangent);

    float lightRadius = 0.20; // 物理光源半径，控制软阴影虚化程度
    int SAMPLES = 8;         // 采样数：8次采样提供性能 and 画面的完美平衡
    int unoccluded = 0;

    for (int i = 0; i < SAMPLES; i++)
    {
        float xi1 = rand_float(seed);
        float xi2 = rand_float(seed);

        float theta = xi1 * 2.0 * 3.14159265;
        float r = sqrt(xi2) * lightRadius;

        float3 offset = Tangent * (r * cos(theta)) + Bitangent * (r * sin(theta));
        float3 sampleLightDir = normalize(L * 10.0 + offset); // 假设光源切面位于相距 10 的地方

        RayDesc shadowRayDesc;
        shadowRayDesc.Origin = P + N * EPSILON; // 沿法线偏移避免阴影自相交（Shadow Acne）
        shadowRayDesc.Direction = sampleLightDir;
        shadowRayDesc.TMin = 0.0;
        shadowRayDesc.TMax = 1e4;

        RayQuery<RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES |
                 RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> sq;
        let rayFlags = RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES |
                 RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH;

        sq.TraceRayInline(accelerationStructure, rayFlags, 0xFF, shadowRayDesc);

        while (sq.Proceed())
        {
            uint instanceID = sq.CandidateRayInstanceCustomIndex();
            uint primIndex = sq.CandidatePrimitiveIndex();

            float2 uv = intersection_uv(instanceID, primIndex, sq.CandidateTriangleBarycentrics());

            uint materialID = instanceLUTBuffer[NonUniformResourceIndex(instanceID)].materialID;
            float4 intersectionColor = textures[NonUniformResourceIndex(materialID)].SampleLevel(textureSampler, uv, 0);

            if (intersectionColor.a < 0.5) {
                // If transparent, continue tracing
            } else {
                // If opaque, stop tracing
                sq.CommitNonOpaqueTriangleHit();
            }
        }

        bool hit = (sq.CommittedStatus() == COMMITTED_TRIANGLE_HIT);
        if (!hit) {
            unoccluded++;
        }
    }

    return float(unoccluded) / float(SAMPLES);
}

[shader("fragment")]
float4 fragMain(VSOutput vertIn) : SV_TARGET {
   float4 baseColor = textures[pc.materialIndex].Sample(textureSampler, vertIn.fragTexCoord);

   // Alpha test
   if (baseColor.a < 0.5) discard;

   float3 P = vertIn.worldPos;
   float3 N = vertIn.fragNormal;

   // 1. Get PBR Material properties
   PBRMaterial mat = get_pbr_material(baseColor);

   // 2. Direct light PBR calculation
   float3 V = normalize(ubo.cameraPos - P);
   float3 L = normalize(lightDir);
   float3 H = normalize(L + V);

   float3 F0 = lerp(float3(0.04), mat.albedo, mat.metallic);

   // Cook-Torrance Specular BRDF terms
   float D = D_GGX(N, H, mat.roughness);
   float3 F_direct = F_Schlick(max(dot(H, V), 0.0), F0);
   float G = GeometrySmith(N, V, L, mat.roughness);

   float3 numerator = D * F_direct * G;
   float denominator = 4.0 * max(dot(N, V), 0.0) * max(dot(N, L), 0.0) + 0.0001;
   float3 specular = numerator / denominator;

   // Diffuse term (energy conservation: kD = (1 - kS) * (1 - metallic))
   float3 kS_direct = F_direct;
   float3 kD_direct = (float3(1.0) - kS_direct) * (1.0 - mat.metallic);
   float3 diffuse = kD_direct * mat.albedo / 3.14159265359;

   // Soft Shadow calculation
   uint seed = uint(vertIn.pos.x) * 1973 + uint(vertIn.pos.y) * 9277 + uint(abs(P.x) * 1000.0) * 26699;
   float shadowFactor = calculate_shadow(P, N, seed);

   // Direct light contribution (Lambertian diffuse + Cook-Torrance specular, scaled by N.L and shadowFactor)
   float NdotL = max(dot(N, L), 0.0);
   float3 directLight = (diffuse + specular) * NdotL * shadowFactor;

   // 3. Ambient / Indirect light calculation (energy conserving with Fresnel blend)
   float3 F_indirect = F_Schlick(max(dot(N, V), 0.0), F0);
   float3 kS_indirect = F_indirect;
   float3 kD_indirect = (float3(1.0) - kS_indirect) * (1.0 - mat.metallic);
   
   float3 ambient = kD_indirect * float3(0.03) * mat.albedo; // 3% base ambient
   
   if (pc.reflective > 0) {
       float3 reflectionColor = get_reflection_color(P, N, V);
       ambient += reflectionColor * kS_indirect;
   }

   float3 finalColor = directLight + ambient;

   return float4(finalColor, baseColor.a);
}