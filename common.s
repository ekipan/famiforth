
; [1] experiments and studies towards a family forth.

; some goals and constraints:
; * finish the interpreter. ape [2]'s design, except nes
;   constrains to rom: no self-modifying code.
; * finish the hardware kernel, especially the tty.
; * port my tetris [3].
; * keep forth-to-nes-hardware interface small for:
; * longer-term: write a c64 kernel.
; * consider/document the TODO design tradeoffs.

; [1]: https://github.com/ekipan/famiforth
; [2]: https://github.com/jkotlinski/durexforth
; [3]: https://github.com/ekipan/sss

; registers:
;   pc   subroutine-threaded, so forth's ip too.
;   sp   return stack offset in page 1.
;   x    push-down parameter stack offset: $ff = depth 1.
;   y/a  scratch. assume these clobber.

; shared nes<->forth interface.
.globalzp L, H, W, InPtr, InLen, TibCap
.global Tib, panic, reset, page, cr, emit_a, key_a
.global push_a, cold

; -- COMMA and UNDERSCORE --

.macro COMMA I ; insert a comma before final x or y.
    .local XY
    .define XY .right(1, {I})
    .if .xmatch({XY}, x) || .xmatch({XY}, y) ; N x, N y, (N) y
        .left(.tcount({I}) - 1, {I}), XY
    .elseif .xmatch({.right(2, {I})}, {x)}) ; (N x)
        .left(.tcount({I}) - 2, {I}), x)
    .else ; all other instructions/directives as-is:
        I
    .endif ; eg: COMMA lda $20 x   -> lda $20,x
.endmacro  ; eg: COMMA sta ($40) y -> sta ($40),y

.macro _ I,J,K,L,M,N,O,P ; list of instructions.
    .ifnblank I J K L M N O P ; up to 8:
        COMMA I
        _ J,K,L,M,N,O,P
    .endif ; eg: _ pha, txa, pha, tya, pha
.endmacro  ; eg: _ lda $20 x, sta ($40) y, jmp foo

; COMMA allows indexed address modes in a macro argument,
; freeing up the overloaded comma for _(underscore).
; it breaks source view but disassembly view works well.
; I prefer dense code; less scrolling means I can see
; more context, but it needs a style rule:

; *************************************************
; underscore rule: loads at start, branches at end.
; *************************************************

; -- DICTIONARY --

.macro ALIAS FLAGS, NAME, XT ; assemble NAMES rom entry.
    .pushseg         ; xt execution token = code address
    .segment "NAMES" ; nt name token = flags+len field address
    .byte FLAGS | .strlen(NAME), NAME, <XT, >XT
    .popseg
.endmacro
; eg: ALIAS 0, "FALSE", zero ; assembles to:
; .segment "NAMES"
;   .byte 5, "FALSE", <zero, >zero

.macro DEF FLAGS, NAME, REST ; assemble NAME for next address.
    .local XT
    ALIAS FLAGS, NAME, XT
XT:
    REST
.endmacro
; eg: DEF 0, "DROP", drop: _ inx, rts ; assembles to:
; .segment "NAMES"
;   .byte 4, "DROP", <drop, >drop
; .segment "CODE"
;   drop: _ inx, rts
