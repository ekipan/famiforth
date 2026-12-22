
.include "common.s" ; macros and overview.

; contents: [m] memory map [k] keyboard
;   [v] video [t] tty [i] interrupts
;
; jump around by grepping crossref markers or names:
;   /\[v0\]/ /code_label:/ /DataLabel:/
;   /ConstantName =/ /HWREGISTER :=/ /CONFIG =/

.segment "NES20" ; in rom file, not loaded in nes memory.

; cart config: https://www.nesdev.org/wiki/Mapper
MAPPER =  0 ; $smmm: w/ sub. 0 nrom, 1 mmc1, 218 nesmon's
MIRROR =  0 ; 0/1: horiz/vert, opposite scroll dir
PROM =    2 ; $nnn: 16k banks at cpu $8000-bfff, $c000-ffff
CROM =    1 ; $nnn: 8k banks on ppu bus
PWRAM =   7 ; \ 1=128b .. 7=8k 8=16k 9=32k .. 14=1024k
PSRAM =   0 ; | prg on cpu, chr on ppu bus
CWRAM =   0 ; | work-ram: volatile.
CSRAM =   0 ; / save-ram: battery-backed.
PERIPH = 35 ; $0-4f: 0 none, 1 joypad, 35 basic keyboard

    ; https://www.nesdev.org/wiki/NES_2.0
    .byte "NES", $1a, <PROM, <CROM ; 0-5
    .byte ((MAPPER&$f)<<4) | ((PSRAM+CSRAM>0)<<1) | MIRROR ; 6
    .byte (MAPPER&$f0) | 8 ; 7: %mmmmffhh fmt nes2.0, hw nes
    .byte >MAPPER, ((PROM>>4)&$f0)|(>CROM)&$f ; 8-9
    .byte (PSRAM<<4)|PWRAM, (CSRAM<<4)|CWRAM ; 10-11
    .byte 0, 0, 0, PERIPH ; 12-15

; [m] MEMORY MAP --------------------------------------------

.zeropage ; $00-ff - system state.

; the parameter stack and scratch space:
   .res 32 ; TODO stack depth Makefile parameter?
L: .res 32 ; \ push-down, x-indexed, split parameter stack
H:         ; / to pass data between words. depth 1: x = $ff.
K: .res 3 ; kernel scratch, interrupt routines only!
W: .res 6 ; forth scratch i.e. for y-indexed pointers.
; - splitting prevents x-misalignment, and:
; - permits push/pop with a single dex/inx instruction.
; - user overflow wraps to free space at end of zeropage.
; - shallow underflow damages scratch first:

; global configuration [i]:
Config: .res 1 ; %in?????k custom irq/nmi, kb scan type.
Nmi:    .res 2 ; \ handler routine pointers. set Config
Irq:    .res 2 ; / to 0 first to update atomically.
Frames: .res 1 ; nmi count, for synching or delaying.
Mutex:  .res 1 ; nonzero: nmi locked, plus draw tally.
; a degenerate draw queue eventually tallies Mutex to 128+,
; the draw interpreter abandons, nmi recovers [v0].

; video driver [v]:  K VCmds
OamPg: .res 1 ; or 0 to use DefaultOam.
VCtrl: .res 1 ; \ shadow registers [v2] sent next draw.
VMask: .res 1 ; | VCtrl.7 ignored: nmi is kept enabled.
VSclX: .res 1 ; | careful of data races. for synchronous
VSclY: .res 1 ; / drawing: 0->VMask, vsync, inc Mutex.
; $0-ff VCmds draw queue indices:
VHead:   .res 1 ; 1) main appends commands here.
VCommit: .res 1 ; 2) main moves this fwd to publish to draw.
VTail:   .res 1 ; 3) draw interprets and moves fwd.
; conceptually tail <= commit <= head, though since they
; wrap in memory that'll often not be literally true.

; tty driver [t]:
CsrCol: .res 1 ; 0-31, width of screen.
CsrRow: .res 1 ; 0-253, except seam rows 30,31,62,63 etc
; vaddr calc drops CsrRow.6-7, so effectively 0-29,32-61.
; last two columns are in overscan caution zone.
; TODO reconsider design, might fix CsrRow in 0-59 instead.

; forth interpreter [f]:
InPtr: .res 2 ; address of next unparsed character.
InLen: .res 2 ; length of current input.
; planned: Base, Here, Latest, Pending.

; BUFFERS are all segmented to experiment with layout:
; $0000-00ff - squeezed into zeropage.
; $0100-01ff - partially overlapping the hardware stack.
; $0200-07ff - free mainboard ram.
; $6000-7fff - cart ram, carved from start of dict space.
; see nes.ld for layout specifics.

.segment "OAM"
.align 256
DefaultOam: .res 256 ; sprites data, at $200 conventionally.
; user can configure via OamPg to reuse this space.

.segment "VCMDS"
.align 256
VCmds: .res 256 ; draw commands queue. encodings: [v1].

.segment "KB"
KWasUp:  .res 9 ; \ 72 bits arrays of scanned
KIsDown: .res 9 ; | keystates, and 72 bits queue
KPress:  .res 9 ; / of unhandled press events.

.segment "TIB"
TibLen = 63
Tib: .res TibLen ; interpreter's terminal input buffer.

; HARDWARE REGISTERS:
; $2000-401f - grep ':=' for quick ref.

; CARTRIDGE MEMORY:
; the word names list is disjoint from compiled code:
;      $6000-ColdHere-1   above buffers reserve.    \
;   ColdHere-Here-1       compiled code and data.   | ram
;       Here-Latest-1     unused dictionary space.  |
;     Latest-ColdLatest-1 \ contiguous names array  /
; ColdLatest-End          / with pointers to code.  \
;      End+1-$bfff        help, samples, etc data.  | rom
;      $c000-$ffff        nes/forth kernel code.    /
; runtime compiles code, data, and names into cartridge ram.
; `find` scans names from ram Latest to rom End.

.import __DICT_LOAD__, __NAMES_LOAD__
ColdHere   = __DICT_LOAD__  ; user code, see table above.
ColdLatest = __NAMES_LOAD__ ; assembled names at $8000.

.segment "DICT"
.res 1 ; dummy byte to appease the linker.

; alternate battery-backed prg-ram banks mapped to
; $6000-7fff for user source long term storage. TODO

.code

; [k] KB DRIVER ---------------------------------------------

;            cycles per line | cumulative
;         jsr wait_XXc ;  6c |  6c  6c  6c <- jsr entry cost
wait_50c: nop          ;  2c |  8c
wait_48c: jsr :+       ; 24c | 32c 30c
        : jsr wait_12c ; 12c | 44c 42c
wait_12c: rts          ;  6c | 50c 48c 12c

; := https://www.nesdev.org/wiki/Family_BASIC_Keyboard#Hardware_interface
KBCTRL := $4016 ; %?????mcr strobe matrix, select column, reset.
KBDATA := $4017 ; %???kkkk? 0 = keys held on current row/column.
; := switching KBCTRL.1 high to low advances to next row.

kb_scan: ; 98c/1221c: scan keys, flag stop->beq, rshift->bcc.
    _ lda #5, sta KBCTRL ; reset to row 0, wait 12c:
    ; dispatch scan type while waiting for reset:
    _ nop, bit 0 ; 5c
    _ lda Config, lsr, bcc @full ; +7/8c = 12/13c
@quick: ; check stop/rshift keys, don't update state.
    _ lda #6, sta KBCTRL, jsr wait_50c ; strobe col 1.
    _ lda KBDATA, lsr  ; read, parse: %0???skrk
  @flags:              ; %kkkkskrk 0 = held.
    _ lsr, lsr, and #2 ; stop->beq, rshift->bcc.
    rts

@full: ; scan the keyboard and queue press events.
    _ lda #4, sta KBCTRL, jsr wait_48c ; strobe col 0.
    ; 9 rows * 2 cols * 4 bits = 72 keys.
    ldy #8             ; scan 9 rows: 8->0.
  @read0:
    _ lda KBDATA, sta K  ; read column 0: %???kkkk? 0 = held
    _ lda #6, sta KBCTRL ; strobe column 1. wait 50c:
    ; interleave work while waiting for the matrix to settle:
    ; cycle counts:     line accum
    lda KIsDown,y      ;  4c  4c  \ save previous inverted
    eor #$ff           ;  2c  6c  | scan while we're here.
    sta KWasUp,y       ;  5c 11c  / 1 = previously unheld.
    _ lda K, asl, asl  ;  7c 18c  %?kkkk?00 <- column 0
    _ asl, and #$f0    ;  4c 22c  %kkkk0000
    sta K              ;  3c 25c
    _ nop, nop, nop, php, plp, jsr wait_12c ; 25c 50c
  @read1:
    _ lda KBDATA, sta K+1 ; read column 1: %???kkkk? 0 = held
    _ lda #4, sta KBCTRL  ; strobe next row column 0, wait 50c:
    _ lda K+1, lsr     ;  5c  5c  %0???kkkk <- column 1
    _ and #$0f, ora K  ;  5c 10c  %kkkkkkkk
    eor #$ff           ;  2c 12c  1 = curr held
    sta KIsDown,y      ;  5c 17c
    and KWasUp,y       ;  4c 21c  1 = curr held & prev unheld
    ora KPress,y       ;  4c 25c  \ add bits
    sta KPress,y       ;  5c 30c  / to queue.
    _ dey, bmi @done   ;  4c 34c  no more rows?
    _ nop, nop, nop, php, plp ; 13c 47c
    _ bpl @read0       ;  3c 50c
  @done:
    _ lda KIsDown+8, eor #$ff ; row 0 raw bits.
    jmp @flags

; --- nmi above, main below, mind the scratch! ---
; y = 8->0 KPress byte index = scan row,
; x = 7->0 that byte's bit index = scan column.

Bitmasks:
    .byte 1, 2, 4, 8, $10, $20, $40, $80

kb_pop_yx: ; clear key y=row x=col from KPress queue.
    _ lda Bitmasks x, eor #$ff, and KPress y, sta KPress y
    rts

kb_find_yx: ; bpl if y/x = first key of queue, leaves a = 0.
    _ ldy #8, bne @start_rows
  @next_row: ; y = 8->0 KPress row index.
    _ lda #0, dey, bmi @rts
  @start_rows:
    _ lda KPress y, beq @next_row
    ; found a row with a key bit on it.
    _ ldx #7, bne @start_cols
  @next_col: ; x = 7->0 key col index.
    _ dex, bmi @next_row
  @start_cols:
    _ lda Bitmasks x, and KPress y, beq @next_col
    _ lda #0 ; found: clear the negative flag.
  @rts:
    rts ; y/x = row/col, bmi if not found.
kb_next_yx = @next_col ; second entrypoint, continuing y/x-1

; next, translate to scancodes and characters:

; https://www.nesdev.org/wiki/Family_BASIC_Keyboard#Matrix
; mesen: en-us->fkb, below: fkb->en-us
ScancodeChars: ;        f1-f8
    .byte   0, 32,  8,  0,0,  0,  0,  0 ; 32=spc 8=bsp
    .byte   0,  0,'1','2',0, 27,'q',  0 ; 27=esc
    .byte 'x','z','e','3',0,'w','s','a'
    .byte 'f','c','5','4',0,'t','r','d'
    .byte 'b','v','7','6',0,'y','g','h'
    .byte 'm','n','9','8',0,'i','u','j'
    .byte '.',',','p','0',0,'o','l','k'
    .byte '=','/','-','`',0,'@', 39,';' ; 39='
    .byte   0,  0, 92,  0,0, 13,'[',']' ; 92=\ 13=ret
    .byte   0, 32,  8,  0,0,  0,  0,  0
    .byte   0,  0,'!','@',0, 27,'Q',  0
    .byte 'X','Z','E','#',0,'W','S','A'
    .byte 'F','C','%','$',0,'T','R','D'
    .byte 'B','V','&','^',0,'Y','G','H'
    .byte 'M','N','(','*',0,'I','U','J'
    .byte '>','<','P',')',0,'O','L','K'
    .byte '+','?','_','~',0,'@','"',':'
    .byte   0,  0,'|',  0,0, 13,'{','}'

kb_char_yx: ; find a = queued character at y/x or 0.
    _ @T = W+0, @Shift = W+1 ; scratch.
    _ lda #0, sta @Shift  ; 0 default scancode.
    _ lda KIsDown+8, and #2, bne @1 ; rshift row 0 key 1
    _ lda KIsDown+1, and #1, beq @2 ; lshift row 7 key 0
@1: _ lda #72, sta @Shift ; 72 shifted scancode offset.
@2: _ jsr kb_find_yx, bpl @check_char, bmi @rts
  @next_char: ; nonproductive key, clear and find another:
    _ ldx @T, jsr kb_pop_yx, jsr kb_next_yx, bmi @rts
  @check_char:                   ; juggle temp @T/x:
    _ tya, asl, asl, asl, sta @T ; @T %0rrrr000   x %00000ccc
    _ txa, ora @T, stx @T        ;  a %0rrrrccc  @T %00000ccc
    _ clc, adc @Shift, tax       ;  x %0rrrrccc+0/72
    _ lda ScancodeChars x, beq @next_char
    _ ldx @T ; a = found character, recover x = column
  @rts:
    _ rts

; the forth interface must preserve x = param stack pointer:

kb_poll: ; ( -- c|0 ) take a queued character if available.
    _ @X = W+2, @Char = W+3 ; scratch.
    _ stx @X ; stash pstack.
    _ jsr kb_char_yx, sta @Char, jsr kb_pop_yx
    _ ldx @X, lda @Char, jmp push_a

key: ; ( -- c ) wait for a character from the key queue.
    _ lda #$fe, and Config, sta Config ; clear b0: @full scan.
    _ lda #0, sta Mutex, beq @2 ; TODO separate draw/kb mutex?
@1: _ inx ; drop zero, poll again:
@2: _ jsr kb_poll
    _ lda L x, beq @1
    _ rts

key_a:
    _ jsr key, lda L x, inx, rts

; [v] VIDEO DRIVER ------------------------------------------

; https://www.nesdev.org/wiki/PPU
; the picture processing unit rejects i/o while drawing the
; screen, draw commands must be sent during 2270c vblank, so
; I encode them into a ring buffer to send asynchronously.
;
; https://github.com/bbbradsmith/NES-ca65-example
; /blob/1bb961dcdf317f39460c0c28a13f33a82/example.s#L200-L232
; design grown out from this, do refer to it!

; [v2] := https://www.nesdev.org/wiki/PPU_registers
PPUCTRL :=   $2000 ; %n?tbsvyx nmi tall bgpat sprpat vert yxtbl
PPUMASK :=   $2001 ; %rgbsbllg dimrgb spr bg leftcol greysc
PPUSTATUS := $2002 ; %vzo????? vblank zerohit overflow
OAMADDR :=   $2003 ; ppu write offset, nonzero corrupts oam!
PPUSCROLL := $2005 ; send x then y \ touch PPUSTATUS
PPUADDR :=   $2006 ; addrh, addrl  / to reset order latch
PPUDATA :=   $2007 ; increments by 1 or 32 (PPUCTRL vert)
OAMDMA :=    $4014 ; (cpu) page to transfer to ppu

draw: ; ~2235c left after nmi prologue.
    _ lda #1, sta Mutex ; lock nmi for synch'd draw in main.
    bit PPUSTATUS ; reset PPUADDR/PPUSCROLL write latch.
    ; load sprites:
    _ lda VMask, sta PPUMASK ; bg/sprites on/off
    _ and #$10, beq :++ ; sprites disabled? -> skip dma
    _ lda OamPg, bne :+ ; custom oam page?
    _ lda #>DefaultOam
:   _ ldy #0, sty OAMADDR, sta OAMDMA ; 519c
:   ; save pstack, interpret draw commands, advance tail:
    _ ldx VTail, jsr @horiz, stx VTail
    ; vblank is possibly blown. construct queues carefully!
    ; restore main's configured drawing mode, vblank willing:
    _ lda VCtrl, ora #$80, sta PPUCTRL
    ; https://www.nesdev.org/wiki/PPU_scrolling#Frequent_pitfalls
    bit PPUSTATUS
    _ lda VSclX, sta PPUSCROLL ; shares PPUADDR register,
    _ lda VSclY, sta PPUSCROLL ; must set *after* draw.
    ; restore invariant: caller can unlock with dec Mutex.
    _ lda #1, sta Mutex ; remove command tally.
    rts

; interpreter loop inlined into most common command set_addr,
; in the middle for branch range reasons.

@horiz: ; incrmode bit clear (+1), default.
    ; nmi always enabled $80:
    _ lda VCtrl, ora #$80, and #$fb, sta PPUCTRL
    bne @loop
@vert: ; incrmode bit set (+32)
    _ lda VCtrl, ora #$84, sta PPUCTRL
    bne @loop
@put: ; (x)y=len val1 val2 val3 ...
    ; assume 1b sends are the common case and don't unroll.
:   inx
    _ lda VCmds x, sta PPUDATA, dey, bne :-
    beq @inx_and_loop
@fill: ; (x)y=len val
    inx
    ; unroll to lower overhead. 32b: 291c->249c, 1b: 12c->19c
    _ tya, lsr      ; c = odd len?
    lda VCmds,x     ; val
    bcs :++
:   _ sta PPUDATA, dey
:   _ sta PPUDATA, dey
    bne :--
    beq @inx_and_loop ; <- unrolls measured from tya to here.
@set_addr: ; a=$hh (x)y=$ll
    ; rely on caller to reset latch, save 4c:
    ;bit PPUSTATUS ; draw bugs? uncomment first (!!)
    _ sta PPUADDR, sty PPUADDR
  @inx_and_loop:
    inx
  @loop: ; [v0] prevent lock-up from a malformed queue:
    inc Mutex       ; reuse nmi lock to tally finished commands
    bmi @abandon    ; >127? probably a runaway queue
  @decode: ; x = cursor into page-aligned ring buffer.
    _ cpx VCommit, beq @rts ; no work left to do?
    ; command bytes:  (x)opcode (arg1 arg2 ...)
    lda VCmds,x     ; (x)a=opcode (arg1 ...)
    inx             ; a=opcode (x)(arg1 ...)
    ldy VCmds,x     ; a=opcode (x)y=(arg1) (...)
    ; in order of likeliness, to squeeze cycles:
    _ cmp #$40, bcc @set_addr ; $0-3f, valid ppu page?
    _ cmp #VPut, beq @put     ; workhorse draw
    _ cmp #VFill, beq @fill   ; clearing/blocking out
    _ cmp #VPace, beq @pace   ; separate batches
    _ cmp #VSend, beq @send   ; usually during setup
    _ cmp #VVert, beq @vert   ; switch to columns
    _ cmp #VHoriz, beq @horiz ; back to default
    ; malformed command.
  @abandon:
    ldx VCommit
  @rts:
    rts
@send: ; (x)y=len $hh $ll
    _ @Ptr = K+0, @Len = K+2 ; local scratch names:
    _ sty @Len, inx
    _ lda VCmds x, sta @Ptr+1, inx
    _ lda VCmds x, sta @Ptr
    ; unrolled. 32b: 566c->486c, 1b: 18c->25c
    _ tya, lsr  ; c = odd len?
    ldy #0      ; scan fwd from 0 to len:
    bcs :++
:   _ lda (@Ptr) y, sta PPUDATA, iny
:   _ lda (@Ptr) y, sta PPUDATA, iny
    _ cpy @Len, bne :--
    beq @inx_and_loop ; <- unrolls measured tya to here.
@pace: ; end frame and defer to next nmi if we've drawn
    ; Mutex: draw stores 1, @horiz inc's, so 2 = no draws:
    _ lda Mutex, cmp #$02, beq @decode ; no draws yet?
    rts

; [v1] VCmds encodings:
; $0-3f: set PPUADDR. other opcodes far away so overflowed
;        addresses are less likely to be misinterpreted:
VHoriz = $a0 ; \ reset/set increment mode
VVert =  $a1 ; / bit PPUCTRL.2 (+1/32)
VPut =   $a2 ; args: len val1 val2 val3 ...
VFill =  $a3 ; args: len val
VSend =  $a4 ; args: len addrh addrl
VPace =  $a5 ; stop drawing until next frame
; unknown opcodes drop the queue, moving VTail to VCommit.

; TODO more high-level words to push commands.

; [t] TTY DRIVER --------------------------------------------

vsync: ; ( -- ) wait for next vblank.
    _ lda #0, sta Mutex ; TODO stash and restore?
    lda Frames
:   _ cmp Frames, beq :-
    rts

vcommit: ; ( -- ) send queued draw commands.
    _ lda VHead, sta VCommit, rts

vcmd: ; append a byte to the queue.
    ldy VHead
    ; TODO vsync to progress if VHead at VTail? probably
    ; lots of degenerate edge cases. needs research.
    sta VCmds,y
    _ inc VHead, rts

; nw ntb0 -> [ $2000-23ff ][ $2400-27ff ] <- ne ntb1  \ 1k
; sw ntb2 -> [ $2800-2bff ][ $2c00-2fff ] <- se ntb3  / each
;
; most carts map nametables 0-3 to the ppu internal 2k,
; mirroring either horizontally or vertically. ntb1 and 2 are
; contiguous in memory and pair with both configurations.

vaddr_csr: ; put cursor vaddr onto draw queue.
    _ ldy CsrRow, lda CsrCol
vaddr_ya:
    _ and #$1f, sta W+1 ; compute: $2400 + ((y&63)<<5|(a&31))
    _ lda #$00, sta W           ; W %00000000  y %??rrrrrr
    _ tya, asl, asl, asl, rol W ; W %0000000r  a %rrrrr000
    _ asl, rol W, asl, rol W    ; W %00000rrr  a %rrr00000
    _ ora W+1, sta W+1
    _ lda W, clc, adc #$24, jsr vcmd ; vaddrh
    _ lda W+1, jmp vcmd ; vaddrl

space:
    lda #' '
emit_a:
    jsr push_a
rawemit: ; ( c -- ) display a character.
    _ lda CsrCol, cmp #32, bcc :+ ; still on screen?
    jsr cr ; no: go to next line
:   _ jsr vaddr_csr, inc CsrCol
    _ lda #VPut, jsr vcmd, lda #1, jsr vcmd ; put one
    _ lda L x, inx, jsr vcmd, jmp vcommit   ; character

cr: ; ( -- ) move the cursor to the start of next line.
    _ lda #VPace, jsr vcmd ; 64b is risky, pace before/after.
    _ lda #$00, sta CsrCol  ; col = 0, increment row:
    _ ldy CsrRow, jsr @iny, sty CsrRow, jsr @clear ; and clear.
    _ ldy CsrRow, jsr @iny, jsr @clear ; and below screen.
    ; TODO scroll.
    _ lda #VPace, jsr vcmd, jmp vcommit
@iny:
    _ iny, tya, and #31, cmp #30, bcc :+ ; still in-screen?
    _ iny, iny ; pass over attrtable seam.
:   rts
@clear:
    _ lda #0, jsr vaddr_ya ; at row address:
    _ lda #VFill, jsr vcmd ; fill
    _ lda #32, jsr vcmd    ; an entire row
    _ lda #' ', jmp vcmd   ; with spaces

page: ; ( -- ) init and clear the screen.
    ; called on reset, must enable nmi directly! but *also*
    ; must be callable during normal interpreter use. ~0.6f.
    _ lda #1, sta Mutex ; lock nmi if it's running.
    _ lda #0, sta Config, sta VMask, sta CsrRow, sta CsrCol
    _ sta VCommit, sta VTail, sta VHead ; delete the queue
    _ lda #0, sta VSclX, sta VSclY
    ; https://www.nesdev.org/wiki/Overscan
    _ lda #$81, sta VCtrl, sta PPUCTRL ; enable nmi, ntb1.
    jsr vsync ; also frees the Mutex.
    ; set the palette:
    _ lda #$3f, ldy #0, bit PPUSTATUS, sta PPUADDR, sty PPUADDR
:   _ lda RomPalette y, sta PPUDATA, iny, cpy #32, bne :-
    ; clear nametables 1 and 2, see illustration below:
    _ stx W ; save pstack
    _ ldy #$24, lda #0, bit PPUSTATUS, sty PPUADDR, sta PPUADDR
    _ ldy #$08, ldx #0
:   sta PPUDATA
    _ inx, bne :- ; 256 bytes
    _ dey, bne :- ; 8 pages = ntb1/2
    _ ldx W ; restore pstack
    _ lda #$0a, sta VMask ; bg on, sprites off
    rts

RomPalette:
    .repeat 8
        .byte $0F, $29, $17, $20
    .endrepeat

; [i] INTERRUPTS --------------------------------------------

nmi: ; vblank: 2270c deadline to finish drawing
    _ pha, txa, pha, tya, pha
    _ bit Config, bvc :+ ; default nmi service?
    jmp (Nmi) ; no, custom
:   _ lda Mutex, bne resume ; re-entered?
    inc Frames ; notify main a vblank happened.
    jsr draw   ; store 1 in Mutex and process queue.
    ; TODO poll Joy1? sound?
    jsr kb_scan
    beq reset ; pressed stop? TODO recover instead.
    _ lda #0, sta Mutex ; unlock next frame
resume:
    _ pla, tay, pla, tax, pla, rti

irq: ; unused, but configurable.
    _ pha, txa, pha, tya, pha
    _ bit Config, bpl resume
    jmp (Irq)

; := https://www.nesdev.org/wiki/APU#Registers
DMCFREQ :=  $4010 ; TODO document.
APUCOUNT := $4017

panic: ; jsr here to see the previous stack frame.
    _ pha, lda #0, sta Config, pla ; disable custom irq
    _ brk, nop ; show debugger, then reset:
reset: ; just powered on, turn off all the things:
    _ sei, cld ; irq, decimal mode
    _ lda #$40, ldx #$ff, txs, inx ; stacks, sound, screen:
    _ sta APUCOUNT, stx DMCFREQ, stx PPUCTRL, stx PPUMASK
    ; TODO init banks?
    bit PPUSTATUS ; nudge ppu, wait 2 frames for warm up:
:   _ bit PPUSTATUS, bpl :- ; first frame.
    _ lda #$00
:   ; clear ram in the free time between frames:
    _ sta $000 x, sta $100 x, sta $200 x, sta $300 x
    _ sta $400 x, sta $500 x, sta $600 x, sta $700 x
    _ inx, bne :-
:   _ bit PPUSTATUS, bpl :- ; second frame.
    jsr page ; clear bg, start nmi, start main
:   jsr line
    jmp :-

.segment "VECTORS"

    ; [i0] nes.ld fills space before with nops, then:
    jmp panic ; underflow returns to $fefe, nop-slides here.
    .addr nmi, reset, irq
