// Standalone Pocket 3 webcam diagnostic. UVC 1.5 §§3.7.2, 4.2.2.1, A.9.
#include <CoreFoundation/CoreFoundation.h>
#include "PocketUSB.h"
#include <libkern/OSByteOrder.h>
#include <signal.h>
#include <time.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { SET_CUR = 1, CUR = 0x81, MINIMUM, MAXIMUM, RES, LEN, INFO, DEF };
enum { ZOOM = 0x0b, ZOOM_REL, PT, PT_REL };
static PocketUSB *usb;

static int inspect(void) {
    const UInt8 sizes[] = {2, 3, 8, 4};
    const UInt8 requests[] = {INFO, MINIMUM, MAXIMUM, RES, DEF, CUR};
    int ok = 1;
    for (int s = ZOOM; s <= PT_REL; s++) {
        // UVC Camera Terminal bmControls D9..D12.
        if (!(pocket_controls(usb) & (1u << (9 + s - ZOOM)))) {
            printf("%02x not advertised\n", s);
            continue;
        }
        for (size_t i = 0; i < sizeof requests; i++) {
            UInt8 r = requests[i], n = r == INFO ? 1 : sizes[s - ZOOM], data[8] = {0};
            if (!pocket_transfer(usb, s, r, data, n)) { ok = 0; continue; }
            printf("%02x %02x:", s, r);
            for (int j = 0; j < n; j++) printf(" %02x", data[j]);
            if (n == 8) printf(" (%d, %d)", (int32_t)OSReadLittleInt32(data,0), (int32_t)OSReadLittleInt32(data,4));
            if (n == 2) printf(" (%u)", OSReadLittleInt16(data,0));
            puts("");
        }
    }
    return ok;
}

// macOS arm64 and x86_64 are little endian. PT is two signed LE32s.
typedef struct { int32_t pan, tilt; } Pose;
_Static_assert(sizeof(Pose) == 8, "Unexpected PT layout");
static volatile sig_atomic_t interrupted;
static void interruptProbe(int signalNumber) { interrupted = signalNumber; }

static int sample(UInt8 selector, const char *phase) {
    // One read per nominal UHD 420v frame for one second, not a settling rule.
    const unsigned fps = 30;
    double start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9;
    double elapsed;
    do {
        Pose p;
        UInt16 z;
        elapsed = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9 - start;
        if (selector == PT) {
            if (!pocket_transfer(usb, PT, CUR, &p, sizeof p)) return 0;
            printf("%s %.6f %d %d\n", phase, elapsed, p.pan, p.tilt);
        } else {
            if (!pocket_transfer(usb, ZOOM, CUR, &z, sizeof z)) return 0;
            printf("%s %.6f %u\n", phase, elapsed, z);
        }
        if (elapsed < 1) usleep(1000000 / fps);
    } while (elapsed < 1 && !interrupted);
    return !interrupted;
}

static int roundTrip(UInt8 selector, int coarseZoom) {
    UInt8 info;
    if (!(pocket_controls(usb) & (1u << (9 + selector - ZOOM))) ||
        !pocket_transfer(usb, selector, INFO, &info, 1) || (info & 7) != 3) {
        fprintf(stderr, "Need advertised, enabled GET/SET on selector %02x\n", selector);
        return 0;
    }
    signal(SIGINT, interruptProbe);
    signal(SIGTERM, interruptProbe);
    signal(SIGHUP, interruptProbe);
    signal(SIGPIPE, SIG_IGN);
    Pose saved, target, step, low, high;
    UInt16 zoom, next, increment, zlow, zhigh;
    void *from, *to;
    UInt16 size;
    if (selector == PT) {
        if (!pocket_transfer(usb, PT, MINIMUM, &low, sizeof low) || !pocket_transfer(usb, PT, MAXIMUM, &high, sizeof high) ||
            !pocket_transfer(usb, PT, RES, &step, sizeof step) || !pocket_transfer(usb, PT, CUR, &saved, sizeof saved)) return 0;
        // Only exercise the measured Pocket 3 one-degree step, toward zero.
        if (step.pan != 3600 || step.tilt != 3600 || saved.pan < low.pan || saved.pan > high.pan ||
            saved.tilt < low.tilt || saved.tilt > high.tilt) {
            fprintf(stderr, "Expected 3600 per axis, got %d,%d, pose %d,%d in [%d,%d] x [%d,%d] required. Reinspect device.\n",
                    step.pan, step.tilt, saved.pan, saved.tilt, low.pan, high.pan, low.tilt, high.tilt);
            return 0;
        }
        target.pan = saved.pan + (saved.pan > 0 ? -step.pan : step.pan);
        target.tilt = saved.tilt + (saved.tilt > 0 ? -step.tilt : step.tilt);
        if (target.pan < low.pan || target.pan > high.pan || target.tilt < low.tilt || target.tilt > high.tilt) {
            fprintf(stderr, "Target %d,%d outside [%d,%d] x [%d,%d]. Reposition before testing.\n",
                    target.pan, target.tilt, low.pan, high.pan, low.tilt, high.tilt);
            return 0;
        }
        printf("saved %d %d target %d %d\n", saved.pan, saved.tilt, target.pan, target.tilt);
        from = &saved; to = &target; size = sizeof saved;
    } else {
        if (!pocket_transfer(usb, ZOOM, MINIMUM, &zlow, 2) || !pocket_transfer(usb, ZOOM, MAXIMUM, &zhigh, 2) ||
            !pocket_transfer(usb, ZOOM, RES, &increment, 2) || !pocket_transfer(usb, ZOOM, CUR, &zoom, 2)) return 0;
        if (increment != 1 || zlow != 100 || zhigh != 400 || zoom < zlow || zoom > zhigh) {
            fprintf(stderr, "Expected 100..400 step 1, got %u..%u step %u current %u. Reinspect device.\n",
                    zlow, zhigh, increment, zoom);
            return 0;
        }
        // Compare one reported step with a tenth of the base zoom value.
        if (coarseZoom) increment = zlow / 10;
        next = zoom + increment > zhigh ? zoom - increment : zoom + increment;
        printf("saved %u target %u\n", zoom, next);
        from = &zoom; to = &next; size = sizeof zoom;
    }
    fflush(stdout);
    if (interrupted) return 0;
    int moved = pocket_transfer(usb, selector, SET_CUR, to, size) && sample(selector, "out");
    int restored = pocket_transfer(usb, selector, SET_CUR, from, size);
    if (!restored) fprintf(stderr, "RESTORE FAILED. Check the camera manually.\n");
    int sampled = restored && sample(selector, "return");
    return moved && sampled;
}

int main(int argc, char **argv) {
    if (argc > 2 || (argc == 2 && strcmp(argv[1], "--move-return") && strcmp(argv[1], "--zoom-return") &&
                     strcmp(argv[1], "--zoom-tenth-return") && strcmp(argv[1], "--extensions") && strcmp(argv[1], "--stream"))) {
        fprintf(stderr, "Usage: uvc [--extensions | --stream | --move-return | --zoom-return | --zoom-tenth-return]. Default is read-only.\n");
        return EXIT_FAILURE;
    }
    int streaming = argc == 2 && !strcmp(argv[1], "--stream");
    usb = pocket_open(streaming, 1);
    if (!usb) return EXIT_FAILURE;
    int ok = streaming ? pocket_stream_info(usb) : argc == 1 ? inspect() :
        !strcmp(argv[1], "--extensions") ? pocket_extension_info(usb) : roundTrip(!strcmp(argv[1], "--move-return") ? PT : ZOOM, !strcmp(argv[1], "--zoom-tenth-return"));
    pocket_close(usb);
    return ok ? EXIT_SUCCESS : EXIT_FAILURE;
}
