// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// SimpleNvGpu — lecture des boot-args depuis IODeviceTree:/options (NVRAM).
//
// Boot-args reconnus :
//   -snvgoff        le kext refuse de se rattacher
//   -snvgdbg        logs détaillés, active la méthode ReadReg de l'IOUserClient
//   snvgphase=N     phase max autorisée (1 par défaut)
//                     1 : lecture seule (identification)
//                     2 : + bus-master, MSI, préparation GSP en mémoire système
//   -snvgwrite      autorise NvMmio::wr32 (aucun appel n'existe encore)
//   -snvgfb         active SimpleNvFramebuffer (passthrough du framebuffer GOP)
#pragma once
#include <stdint.h>

namespace snvg {

bool bootFlag(const char *flag);                    // ex. "-snvgdbg"
bool bootValue(const char *key, uint32_t *outValue); // ex. "snvgphase"

} // namespace snvg
