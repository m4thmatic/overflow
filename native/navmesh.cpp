#include <DetourAlloc.h>
#include <DetourNavMesh.h>
#include <DetourNavMeshQuery.h>
#include <path_inset.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <limits>
#include <memory>
#include <span>

namespace {
struct MeshHeader {
    int magic;
    int version;
    int count;
    dtNavMeshParams params;
};
struct TileHeader {
    dtTileRef ref;
    int size;
};
struct Mesh {
    dtNavMesh* mesh = nullptr;
    dtNavMeshQuery* query = nullptr;
    ~Mesh() { dtFreeNavMeshQuery(query); dtFreeNavMesh(mesh); }
};

void error(char* out, int size, const char* message) {
    if (out && size > 0) {
        std::snprintf(out, static_cast<size_t>(size), "%s", message);
    }
}
bool finite3(const float* p) {
    return std::isfinite(p[0]) && std::isfinite(p[1]) && std::isfinite(p[2]);
}
bool valid_tile(const dtMeshHeader& h, int size, int max_polys) {
    if (h.magic != DT_NAVMESH_MAGIC || h.version != DT_NAVMESH_VERSION ||
        h.polyCount <= 0 || h.polyCount > max_polys || h.vertCount <= 0 ||
        h.maxLinkCount <= 0 || h.detailMeshCount < 0 || h.detailVertCount < 0 ||
        h.detailTriCount < 0 || h.bvNodeCount < 0 || h.offMeshConCount < 0 ||
        h.offMeshBase < 0 || h.offMeshBase > h.polyCount ||
        h.offMeshConCount > h.polyCount - h.offMeshBase) {
        return false;
    }
    size_t total = (sizeof(dtMeshHeader) + 3u) & ~size_t(3);
    auto add = [&total, size](int count, size_t width) {
        if (count < 0 || static_cast<size_t>(count) > static_cast<size_t>(size) / width)
            return false;
        const size_t bytes = (static_cast<size_t>(count) * width + 3u) & ~size_t(3);
        total += bytes;
        return total <= static_cast<size_t>(size);
    };
    return add(h.vertCount, sizeof(float) * 3) && add(h.polyCount, sizeof(dtPoly)) &&
        add(h.maxLinkCount, sizeof(dtLink)) && add(h.detailMeshCount, sizeof(dtPolyDetail)) &&
        add(h.detailVertCount, sizeof(float) * 3) && add(h.detailTriCount, 4) &&
        add(h.bvNodeCount, sizeof(dtBVNode)) && add(h.offMeshConCount, sizeof(dtOffMeshConnection));
}
}

#define API extern "C" __declspec(dllexport)

API void* __cdecl overflow_nav_open(const char* path, char* err, int err_size) {
    if (!path) { error(err, err_size, "mesh path is missing"); return nullptr; }
    std::ifstream file(path, std::ios::binary | std::ios::ate);
    if (!file) { error(err, err_size, "cannot open navmesh file"); return nullptr; }
    const auto file_size = file.tellg();
    file.seekg(0);
    MeshHeader header{};
    if (!file.read(reinterpret_cast<char*>(&header), sizeof(header)) ||
        header.magic != 0x4d534554 || header.version != 1 || header.count <= 0 ||
        header.count > 16384 || header.count > header.params.maxTiles ||
        !finite3(header.params.orig) || !std::isfinite(header.params.tileWidth) ||
        !std::isfinite(header.params.tileHeight) ||
        header.params.tileWidth <= 0 || header.params.tileHeight <= 0 ||
        header.params.maxTiles <= 0 || header.params.maxTiles > 16384 ||
        header.params.maxPolys <= 0 || header.params.maxPolys > (1 << 20)) {
        error(err, err_size, "invalid or unsupported navmesh header"); return nullptr;
    }
    auto result = std::make_unique<Mesh>();
    result->mesh = dtAllocNavMesh();
    if (!result->mesh || dtStatusFailed(result->mesh->init(&header.params))) {
        error(err, err_size, "cannot initialize Detour navmesh"); return nullptr;
    }
    for (int i = 0; i < header.count; ++i) {
        TileHeader tile{};
        if (!file.read(reinterpret_cast<char*>(&tile), sizeof(tile)) || !tile.ref ||
            tile.size < static_cast<int>(sizeof(dtMeshHeader)) ||
            tile.size > 16 * 1024 * 1024 ||
            static_cast<std::streamoff>(tile.size) > file_size - file.tellg()) {
            error(err, err_size, "invalid or truncated navmesh tile"); return nullptr;
        }
        auto* data = static_cast<unsigned char*>(dtAlloc(tile.size, DT_ALLOC_PERM));
        if (!data) { error(err, err_size, "cannot allocate navmesh tile"); return nullptr; }
        if (!file.read(reinterpret_cast<char*>(data), tile.size)) {
            dtFree(data); error(err, err_size, "cannot read navmesh tile"); return nullptr;
        }
        dtMeshHeader tile_header{};
        std::memcpy(&tile_header, data, sizeof(tile_header));
        if (!valid_tile(tile_header, tile.size, header.params.maxPolys) ||
            dtStatusFailed(result->mesh->addTile(data, tile.size, DT_TILE_FREE_DATA, tile.ref, nullptr))) {
            dtFree(data); error(err, err_size, "invalid or incompatible Detour tile"); return nullptr;
        }
        const dtNavMesh& loaded = *result->mesh;
        for (int i = 0; i < loaded.getMaxTiles(); ++i) {
            const dtMeshTile* tile = loaded.getTile(i);
            if (!tile || !tile->header) continue;
            const dtPolyRef base = loaded.getPolyRefBase(tile);
            for (int j = 0; j < tile->header->offMeshConCount; ++j) {
                const unsigned int poly = tile->offMeshCons[j].poly;
                if (poly >= static_cast<unsigned int>(tile->header->polyCount)) {
                    error(err, err_size, "invalid navmesh off-mesh connection"); return nullptr;
                }
                if (dtStatusFailed(result->mesh->setPolyFlags(base | poly, tile->polys[poly].flags | 0x0008))) {
                    error(err, err_size, "cannot disable navmesh off-mesh connection"); return nullptr;
                }
            }
        }
    }
    result->query = dtAllocNavMeshQuery();
    if (!result->query || dtStatusFailed(result->query->init(result->mesh, 2048))) {
        error(err, err_size, "cannot initialize Detour path query"); return nullptr;
    }
    return result.release();
}

API void __cdecl overflow_nav_close(void* handle) { delete static_cast<Mesh*>(handle); }

// Coordinates use Ashita's X/Y for the ground plane and Z for height.
API int __cdecl overflow_nav_path(void* handle, const float* start, const float* end,
                               float* points, int capacity, float clearance, char* err, int err_size) {
    if (!handle || !start || !end || !points || capacity < 2 || !finite3(start) || !finite3(end) ||
        !std::isfinite(clearance) || clearance <= 0.0f || clearance > 10.0f) {
        error(err, err_size, "invalid path query"); return -1;
    }
    auto* nav = static_cast<Mesh*>(handle);
    const float from[3] = { start[0], -start[2], -start[1] };
    const float to[3] = { end[0], -end[2], -end[1] };
    const float extents[3] = { 2.5f, 5.0f, 2.5f };
    dtQueryFilter filter;
    filter.setExcludeFlags(0x0010 | 0x0008);
    dtPolyRef from_ref = 0, to_ref = 0;
    float from_point[3]{}, to_point[3]{};
    if (dtStatusFailed(nav->query->findNearestPoly(from, extents, &filter, &from_ref, from_point)) || !from_ref) {
        error(err, err_size, "player is not near the navmesh"); return -1;
    }
    if (std::hypot(from[0] - from_point[0], from[2] - from_point[2]) > 0.05f) {
        error(err, err_size, "player is outside the navmesh; move onto it before navigating"); return -1;
    }
    if (dtStatusFailed(nav->query->findNearestPoly(to, extents, &filter, &to_ref, to_point)) || !to_ref) {
        error(err, err_size, "destination is not near the navmesh"); return -1;
    }
    dtPolyRef corridor[512]{};
    int corridor_count = 0;
    dtStatus status = nav->query->findPath(from_ref, to_ref, from_point, to_point, &filter,
                                            corridor, &corridor_count, 512);
    if (dtStatusFailed(status) || dtStatusDetail(status, DT_PARTIAL_RESULT) ||
        dtStatusDetail(status, DT_BUFFER_TOO_SMALL) || corridor_count == 0 ||
        corridor[corridor_count - 1] != to_ref) {
        error(err, err_size, "no complete navmesh path"); return -1;
    }
    const int count = pathinset::pullString(*nav->query, filter,
        std::span<const dtPolyRef>(corridor, corridor_count), from_point, to_point,
        clearance + pathinset::kBerthMargin, points, capacity);
    if (count < 1 || count >= capacity ||
        std::hypot(points[(count - 1) * 3] - to_point[0], points[(count - 1) * 3 + 2] - to_point[2]) > 0.01f) {
        error(err, err_size, "cannot produce a complete clearance-aware navmesh path"); return -1;
    }

    // Sample the entire path; an inset corridor can still be too narrow for the requested clearance.
    const float sample_extents[3] = { 0.15f, 3.0f, 0.15f };
    for (int i = 0; i < count; ++i) {
        const float* a = &points[i * 3];
        const float* b = &points[std::min(i + 1, count - 1) * 3];
        const int steps = std::max(1, static_cast<int>(std::ceil(std::hypot(b[0] - a[0], b[2] - a[2]) / 0.15f)));
        for (int j = 0; j <= steps; ++j) {
            const float t = static_cast<float>(j) / steps;
            const float point[3] = { a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t,
                                     a[2] + (b[2] - a[2]) * t };
            float nearest[3]{}, wall[3]{}, normal[3]{}, distance = 0.0f;
            dtPolyRef ref = 0;
            status = nav->query->findNearestPoly(point, sample_extents, &filter, &ref, nearest);
            if (dtStatusFailed(status) || !ref ||
                std::hypot(point[0] - nearest[0], point[2] - nearest[2]) > 0.05f) {
                error(err, err_size, "clearance route leaves the navmesh"); return -1;
            }
            if (j == 0 && i + 1 < count) {
                const float length = std::hypot(b[0] - a[0], b[2] - a[2]);
                const float offset = length > 0.01f ? 0.01f / length : 0.5f;
                const float ray_start[3] = { a[0] + (b[0] - a[0]) * offset,
                                             a[1] + (b[1] - a[1]) * offset,
                                             a[2] + (b[2] - a[2]) * offset };
                dtPolyRef ray_ref = 0;
                float ray_nearest[3]{};
                status = nav->query->findNearestPoly(ray_start, sample_extents, &filter, &ray_ref, ray_nearest);
                if (dtStatusFailed(status) || !ray_ref ||
                    std::hypot(ray_start[0] - ray_nearest[0], ray_start[2] - ray_nearest[2]) > 0.01f) {
                    error(err, err_size, "clearance route leaves the navmesh"); return -1;
                }
                float hit = 0.0f, hit_normal[3]{};
                dtPolyRef visited[512]{};
                int visited_count = 0;
                status = nav->query->raycast(ray_ref, ray_nearest, b, &filter, &hit, hit_normal,
                                            visited, &visited_count, 512);
                if (dtStatusFailed(status) || dtStatusDetail(status, DT_BUFFER_TOO_SMALL) ||
                    dtStatusDetail(status, DT_OUT_OF_NODES) || hit < 1.0f) {
                    if (err && err_size > 0)
                        std::snprintf(err, static_cast<size_t>(err_size),
                                      "clearance route crosses a navmesh wall near (%.2f, %.2f), t=%.3f",
                                      ray_nearest[0], -ray_nearest[2], hit);
                    return -1;
                }
            }
            if (dtStatusFailed(nav->query->findDistanceToWall(ref, nearest, clearance + 0.1f, &filter, &distance, wall, normal))) {
                error(err, err_size, "cannot check navmesh wall clearance"); return -1;
            }
            if (distance + 0.001f < clearance) {
                if (err && err_size > 0)
                    std::snprintf(err, static_cast<size_t>(err_size),
                                  "route wall clearance %.2f below %.2f at (%.2f, %.2f)",
                                  distance, clearance, point[0], -point[2]);
                return -1;
            }
        }
    }
    for (int i = 0; i < count; ++i) {
        const float h = points[i * 3 + 1], y = points[i * 3 + 2];
        points[i * 3 + 1] = -y;
        points[i * 3 + 2] = -h;
    }
    return count;
}
