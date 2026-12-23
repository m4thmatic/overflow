#include <cstdio>
#include <cstdlib>

extern "C" void* __cdecl overflow_nav_open(const char*, char*, int);
extern "C" void __cdecl overflow_nav_close(void*);
extern "C" int __cdecl overflow_nav_path(void*, const float*, const float*, float*, int, float, char*, int);

int main(int argc, char** argv) {
    if (argc != 8 && argc != 9) {
        std::fprintf(stderr, "Usage: navprobe mesh startX startY startZ endX endY endZ [clearance]\n");
        return 2;
    }
    float start[3], end[3];
    for (int i = 0; i < 3; ++i) {
        start[i] = static_cast<float>(std::atof(argv[i + 2]));
        end[i] = static_cast<float>(std::atof(argv[i + 5]));
    }
    char error[256]{};
    void* mesh = overflow_nav_open(argv[1], error, sizeof(error));
    if (!mesh) { std::fprintf(stderr, "%s\n", error); return 1; }
    float points[512 * 3]{};
    const float clearance = argc == 9 ? static_cast<float>(std::atof(argv[8])) : 0.4f;
    const int count = overflow_nav_path(mesh, start, end, points, 512, clearance, error, sizeof(error));
    overflow_nav_close(mesh);
    if (count < 0) { std::fprintf(stderr, "%s\n", error); return 1; }
    for (int i = 0; i < count; ++i)
        std::printf("%.3f %.3f %.3f\n", points[i * 3], points[i * 3 + 1], points[i * 3 + 2]);
    return 0;
}
