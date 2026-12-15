#include "PocketUSB.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef IOUSBInterfaceInterface942 **Interface;
struct PocketUSB {
    Interface usb;
    UInt8 number, terminal;
    uint16_t controls;
    char serial[256]; // USB string descriptors have an 8-bit byte length.
};
void pocket_close(PocketUSB *device) {
    if (!device) return;
    if (device->usb) (*device->usb)->Release(device->usb);
    free(device);
}
uint16_t pocket_controls(PocketUSB *device) { return device->controls; }
const char *pocket_serial(PocketUSB *device) { return device->serial; }

static int property(io_service_t service, CFStringRef name) {
    CFTypeRef value = IORegistryEntryCreateCFProperty(service, name, NULL, 0);
    int result = -1;
    if (value) {
        if (CFGetTypeID(value) == CFNumberGetTypeID())
            CFNumberGetValue(value, kCFNumberIntType, &result);
        CFRelease(value);
    }
    return result;
}

static int connectPocket(PocketUSB *device, int streaming, int diagnostics) {
    Interface usb = NULL;
    io_iterator_t iter;
    if (IOServiceGetMatchingServices(kIOMainPortDefault,
        IOServiceMatching("IOUSBHostInterface"), &iter)) return 0;
    io_service_t item, match = 0;
    int count = 0;
    while ((item = IOIteratorNext(iter))) {
        if (property(item, CFSTR("idVendor")) == 0x2ca3 &&
            property(item, CFSTR("idProduct")) == 0x0023 &&
            property(item, CFSTR("bInterfaceClass")) == 14 &&
            property(item, CFSTR("bInterfaceSubClass")) == (streaming ? 2 : 1)) {
            if (++count == 1) { match = item; continue; }
        }
        IOObjectRelease(item);
    }
    IOObjectRelease(iter);
    if (count != 1) {
        if (match) IOObjectRelease(match);
        fprintf(stderr, "Expected one 2ca3:0023 requested video interface, found %d. Connect a single Pocket 3 in Webcam mode.\n", count);
        return 0;
    }
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score;
    IOReturn status = IOCreatePlugInInterfaceForService(match, kIOUSBInterfaceUserClientTypeID,
        kIOCFPlugInInterfaceID, &plugin, &score);
    CFTypeRef serial = IORegistryEntrySearchCFProperty(match, kIOServicePlane, CFSTR("USB Serial Number"),
        NULL, kIORegistryIterateParents | kIORegistryIterateRecursively);
    if (serial && CFGetTypeID(serial) == CFStringGetTypeID())
        CFStringGetCString(serial, device->serial, sizeof device->serial, kCFStringEncodingUTF8);
    if (serial) CFRelease(serial);
    IOObjectRelease(match);
    if (status || !plugin) { fprintf(stderr, "USB plugin: %#x\n", status); return 0; }
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID942),
                                         (LPVOID *)&usb);
    (*plugin)->Release(plugin);
    if (hr || !usb) { fprintf(stderr, "USB interface: %#x\n", (unsigned)hr); return 0; }
    device->usb = usb;
    if ((*usb)->GetInterfaceNumber(usb, &device->number)) return 0;
    if (streaming) return 1;
    const UInt8 *d = NULL;
    while ((d = (const UInt8 *)(*usb)->FindNextAssociatedDescriptor(usb, d, 0x24))) {
        if (diagnostics) {
            printf("VC %u descriptor:", device->number);
            for (int i = 0; i < d[0]; i++) printf(" %02x", d[i]);
            puts("");
        }
        // CS_INTERFACE, VC_INPUT_TERMINAL, ITT_CAMERA (0x0201).
        if (d[0] >= 17 && d[2] == 2 && d[4] == 1 && d[5] == 2 &&
            d[14] >= 2 && d[0] >= 15 + d[14]) {
            if (device->terminal) { fprintf(stderr, "Ambiguous camera terminal\n"); return 0; }
            device->terminal = d[3];
            device->controls = d[15] | d[16] << 8;
        }
    }
    if (!device->terminal) fprintf(stderr, "No camera terminal in VC descriptors\n");
    return device->terminal != 0;
}

enum { SET_CUR = 1, CUR = 0x81, MINIMUM, MAXIMUM, RES, LEN, INFO, DEF };
enum { ZOOM = 0x0b, ZOOM_REL, PT, PT_REL };
PocketUSB *pocket_open(int streaming, int diagnostics) {
    PocketUSB *device = calloc(1, sizeof *device);
    if (device && connectPocket(device, streaming, diagnostics)) return device;
    pocket_close(device);
    return NULL;
}

static int transfer(PocketUSB *device, UInt8 entity, UInt8 selector, UInt8 request, void *data, UInt16 length) {
    Interface usb = device->usb;
    IOUSBDevRequest req = {
        .bmRequestType = request == SET_CUR ? 0x21 : 0xa1, .bRequest = request,
        .wValue = selector << 8, .wIndex = (entity << 8) | device->number,
        .wLength = length, .pData = data
    };
    IOReturn status = (*usb)->ControlRequest(usb, 0, &req);
    if (status || req.wLenDone != length) {
        fprintf(stderr, "selector=%02x request=%02x status=%#x bytes=%u/%u\n",
                selector, request, status, (unsigned)req.wLenDone, length);
        return 0;
    }
    return 1;
}

int pocket_transfer(PocketUSB *device, UInt8 selector, UInt8 request, void *data, UInt16 length) {
    return transfer(device, device->terminal, selector, request, data, length);
}

// UVC §§3.7.2.7 and 4.2.2.5. Diagnostic only. Read advertised control
// metadata. For the observed 16-byte controls report only whether the
// current block is empty or DUML-like. Never issue SET or log raw vendor data.
int pocket_extension_info(PocketUSB *device) {
    Interface usb = device->usb;
    const UInt8 *d = NULL;
    int ok = 1;
    while ((d = (const UInt8 *)(*usb)->FindNextAssociatedDescriptor(usb, d, 0x24))) {
        if (d[0] < 24 || d[2] != 6) continue;
        int offset = 22 + d[21]; // bControlSize follows the input pins.
        if (offset >= d[0] || offset + 2 + d[offset] > d[0] || d[20] > 8 * d[offset]) return 0;
        for (int bit = 0; bit < d[20]; bit++) {
            if (!(d[offset + 1 + bit / 8] & (1u << (bit % 8)))) continue;
            UInt8 info = 0, len[2] = {0};
            int hasInfo = transfer(device, d[3], bit + 1, INFO, &info, sizeof info);
            int hasLen = transfer(device, d[3], bit + 1, LEN, len, sizeof len);
            printf("XU %d selector %d GET_INFO=%d GET_LEN=%d\n", d[3], bit + 1,
                   hasInfo ? info : -1, hasLen ? len[0] + (len[1] << 8) : -1);
            if (!hasInfo || !hasLen) ok = 0;
            UInt8 block[16] = {0}; // Both XU selectors reported GET_LEN 16 on 2ca3:0023.
            if (hasInfo && hasLen && (info & 1) && len[0] == sizeof block && len[1] == 0) {
                if (!transfer(device, d[3], bit + 1, CUR, block, sizeof block)) { ok = 0; continue; }
                int nonzero = 0;
                for (size_t i = 0; i < sizeof block; i++) nonzero += block[i] != 0;
                printf("XU %d selector %d GET_CUR nonzero bytes=%d starts with 0x55=%s\n",
                       d[3], bit + 1, nonzero, block[0] == 0x55 ? "yes" : "no");
            }
        }
    }
    return ok;
}

// Pocket 3 reports UVC 1.00. Read its 26-byte VS COMMIT only. Never negotiate
// on behalf of AVFoundation or claim/open its streaming interface.
int pocket_stream_info(PocketUSB *device) {
    Interface usb = device->usb;
    const UInt8 *d = NULL;
    while ((d = (const UInt8 *)(*usb)->FindNextAssociatedDescriptor(usb, d, 0x24))) {
        if (d[0] < 5) continue;
        if (d[2] == 6) printf("format %u MJPEG\n", d[3]);
        if (d[2] == 0x10 && d[0] >= 21) printf("format %u frame-based %.4s\n", d[3], d + 5);
        if ((d[2] == 7 || d[2] == 0x11) && d[0] >= 9)
            printf("frame %u %ux%u\n", d[3], OSReadLittleInt16(d, 5), OSReadLittleInt16(d, 7));
    }
    UInt8 data[26] = {0};
    // wIndex high byte is zero for interface controls (no terminal).
    if (!pocket_transfer(device, 2, CUR, data, sizeof data)) return 0;
    printf("VS %u COMMIT format %u frame %u interval %u x 100ns\n",
           device->number, data[2], data[3], (unsigned)OSReadLittleInt32(data, 4));
    return 1;
}
