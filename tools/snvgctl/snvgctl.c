// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// snvgctl — outil de contrôle de SimpleNvGpu (userspace, IOKit.framework public).
//
//   sudo snvgctl info
//   sudo snvgctl upload <gsp-rm|booter-load|booter-unload|fmc|vbios> <fichier>
//   sudo snvgctl prepare          # préparation GSP en mémoire système
//   sudo snvgctl boot             # séquence matérielle (TODO dans le kext)
//   sudo snvgctl rd <offset>      # lecture BAR0 (boot-arg -snvgdbg requis)
//
// Le kext doit être démarré avec snvgphase=2 pour upload/prepare/boot.

#include <IOKit/IOKitLib.h>
#include <mach/mach_error.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../kext/SimpleNvGpu/SimpleNvShared.h"

static const char *kFwNames[kSnvgFwKindCount] = {
    "gsp-rm", "booter-load", "booter-unload", "fmc", "vbios"
};

static const char *gspStateName(uint32_t s) {
    switch (s) {
        case kSnvgGspNone:     return "none";
        case kSnvgGspFwLoaded: return "firmware chargé";
        case kSnvgGspPrepared: return "préparé";
        case kSnvgGspBooting:  return "boot en cours";
        case kSnvgGspRunning:  return "en marche";
        case kSnvgGspFailed:   return "échec";
        default:               return "?";
    }
}

static io_connect_t openDriver(void) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(SNVG_SERVICE_CLASS));
    if (!svc) {
        fprintf(stderr, "service %s introuvable (kext non chargé ?)\n", SNVG_SERVICE_CLASS);
        exit(1);
    }
    io_connect_t conn = IO_OBJECT_NULL;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &conn);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS) {
        fprintf(stderr, "IOServiceOpen : 0x%x (%s) — lancer avec sudo\n", kr, mach_error_string(kr));
        exit(1);
    }
    return conn;
}

static int check(const char *what, kern_return_t kr) {
    if (kr == KERN_SUCCESS) { printf("%s : OK\n", what); return 0; }
    fprintf(stderr, "%s : échec 0x%x (%s)\n", what, kr, mach_error_string(kr));
    return 1;
}

static int cmdInfo(io_connect_t c) {
    SnvgInfo info;
    size_t sz = sizeof(info);
    kern_return_t kr = IOConnectCallStructMethod(c, kSnvgMethodGetInfo, NULL, 0, &info, &sz);
    if (kr != KERN_SUCCESS) return check("info", kr);
    if (info.abiVersion != SNVG_ABI_VERSION)
        printf("ATTENTION : ABI kext %u != outil %u\n", info.abiVersion, SNVG_ABI_VERSION);
    printf("phase        : %u\n", info.phase);
    printf("PCI          : %04x:%04x subsys %04x:%04x class/rev %08x\n",
           info.vendorId, info.deviceId, info.subsysVendorId, info.subsysId, info.classRev);
    printf("PMC_BOOT_0   : 0x%08x\n", info.pmcBoot0);
    printf("PMC_BOOT_42  : 0x%08x (chipset 0x%03x)\n", info.pmcBoot42, info.chipset);
    printf("BAR0         : %llu MiB\n", (unsigned long long)(info.bar0Size >> 20));
    printf("BAR1         : %llu MiB @ 0x%llx\n", (unsigned long long)(info.bar1Size >> 20),
           (unsigned long long)info.bar1Phys);
    printf("GSP          : %s\n", gspStateName(info.gspState));
    printf("firmwares    :");
    for (int k = 0; k < kSnvgFwKindCount; k++)
        if (info.fwLoadedMask & (1u << k)) printf(" %s", kFwNames[k]);
    printf("\nIRQ (MSI)    : %u\n", info.irqCount);
    printf("framebuffer  : %s\n", info.fbState ? "passthrough GOP actif" : "inactif");
    return 0;
}

static int cmdUpload(io_connect_t c, const char *kindName, const char *path) {
    int kind = -1;
    for (int k = 0; k < kSnvgFwKindCount; k++) if (!strcmp(kindName, kFwNames[k])) kind = k;
    if (kind < 0) { fprintf(stderr, "type inconnu : %s\n", kindName); return 1; }

    FILE *f = fopen(path, "rb");
    if (!f) { perror(path); return 1; }
    fseek(f, 0, SEEK_END);
    long len = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (len <= 0) { fclose(f); fprintf(stderr, "fichier vide\n"); return 1; }
    void *buf = malloc((size_t)len);
    if (!buf || fread(buf, 1, (size_t)len, f) != (size_t)len) {
        fclose(f); free(buf); fprintf(stderr, "lecture échouée\n"); return 1;
    }
    fclose(f);

    uint64_t scalar = (uint64_t)kind;
    kern_return_t kr = IOConnectCallMethod(c, kSnvgMethodUploadFirmware, &scalar, 1, buf, (size_t)len,
                                           NULL, NULL, NULL, NULL);
    free(buf);
    printf("%ld octets envoyés\n", len);
    return check("upload", kr);
}

static int cmdReadReg(io_connect_t c, const char *offStr) {
    uint64_t in = strtoull(offStr, NULL, 0), out = 0;
    uint32_t outCnt = 1;
    kern_return_t kr = IOConnectCallScalarMethod(c, kSnvgMethodReadReg, &in, 1, &out, &outCnt);
    if (kr != KERN_SUCCESS) return check("rd", kr);
    printf("BAR0[0x%06llx] = 0x%08llx\n", (unsigned long long)in, (unsigned long long)out);
    return 0;
}

static void usage(void) {
    fprintf(stderr,
        "usage : snvgctl info\n"
        "        snvgctl upload <gsp-rm|booter-load|booter-unload|fmc|vbios> <fichier>\n"
        "        snvgctl prepare | boot\n"
        "        snvgctl rd <offset>\n");
    exit(2);
}

int main(int argc, char **argv) {
    if (argc < 2) usage();
    io_connect_t c = openDriver();
    int rc;
    if      (!strcmp(argv[1], "info"))                rc = cmdInfo(c);
    else if (!strcmp(argv[1], "upload") && argc == 4) rc = cmdUpload(c, argv[2], argv[3]);
    else if (!strcmp(argv[1], "prepare"))             rc = check("prepare", IOConnectCallScalarMethod(c, kSnvgMethodGspPrepare, NULL, 0, NULL, NULL));
    else if (!strcmp(argv[1], "boot"))                rc = check("boot", IOConnectCallScalarMethod(c, kSnvgMethodGspBoot, NULL, 0, NULL, NULL));
    else if (!strcmp(argv[1], "rd") && argc == 3)     rc = cmdReadReg(c, argv[2]);
    else usage();
    IOServiceClose(c);
    return rc;
}
