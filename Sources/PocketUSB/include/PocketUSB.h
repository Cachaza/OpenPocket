#pragma once
#include <stdint.h>
typedef struct PocketUSB PocketUSB;
PocketUSB *pocket_open(int streaming, int diagnostics);
void pocket_close(PocketUSB *device);
uint16_t pocket_controls(PocketUSB *device);
const char *pocket_serial(PocketUSB *device);
int pocket_transfer(PocketUSB *device, uint8_t selector, uint8_t request,
                    void *data, uint16_t length);
int pocket_stream_info(PocketUSB *device);
int pocket_extension_info(PocketUSB *device);
