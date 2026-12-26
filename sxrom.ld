MEMORY { # rom file contents and cpu/ppu bus addresses:
    HDR: file = %O, start = 0, size = 16, type = ro, fill = yes;
    C00: file = "", start = $0000, size = $0100, type = rw;
    C01: file = "", start = $0100, size = $0100, type = rw;
    C02: file = "", start = $0200, size = $0600, type = rw;
    C60: file = "", start = $6000, size = $0100, type = rw;
    C80: file = %O, start = $8000, size = $4000, type = ro, fill = yes;
    CC0: file = %O, start = $C000, size = $4000, type = ro, fill = yes, fillval = $EA;
    P00: file = %O, start = $0000, size = $2000, type = ro, fill = yes, fillval = $AA;
}
SEGMENTS { # code and data bytes:
    NES20:    load = HDR, type = ro;  # metadata
    ZEROPAGE: load = C00, type = zp;
    KB:       load = C00, type = bss, align = 16;
    TIB:      load = C00, type = bss, align = 16;
    OAM:      load = C02, type = bss, align = 256;
    VCMDS:    load = C02, type = bss, align = 256;
    DICT:     load = C60, type = bss, align = 256, define = yes;
    NAMES:    load = C80, type = ro,  start = $8000;
    CODE:     load = CC0, type = ro;
    RODATA:   load = CC0, type = ro,  align = 16;
    VECTORS:  load = CC0, type = ro,  start = $FFF7;
    FONT:     load = P00, type = ro;
}
