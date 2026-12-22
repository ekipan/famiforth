
.include "common.s" ; macros and overview.

; STACK -----------------------------------------------------

DEF 0, "-1", ; (-n)
neg_one: _ lda #$ff, tay
push_ya: _ dex
put_ya:  _ sty H x, sta L x, rts

DEF 0, "0", ; (-n)
zero:   _ lda #0
push_a: _ dex
put_a:  _ ldy #0, sty H x, sta L x, rts

DEF 0, "1", ; (-n)
one:    _ lda #1, jmp push_a

; eg: _ jsr litc, .byte $12, ...
DEF 0, "LITC", litc: ; (-c) fetch byte after caller.
    ; pop return address into scratch.
    _ pla, sta W, pla, sta W+1
    ; open a pstack slot, fetch, clear high byte.
    _ dex, ldy #1, lda (W) y, sta L x, dey, sty H x
    lda #2 ; one byte value, one byte automatic rts adjust.
vector_plus_a:
    ; adjust scratch vector to jump back to caller.
    _ clc, adc W, sta W, bcc :+
    inc W+1
:   jmp (W)

; eg: _ jsr lit, .word $3456, ...
DEF 0, "LIT", lit: ; (-n) fetch value after caller.
    ; move return address to scratch
    _ pla, sta W, pla, sta W+1
    _ dex ; open slot, then fetch two bytes:
    _ ldy #1, lda (W) y, sta L x
    _ iny,    lda (W) y, sta H x
    _ lda #3, jmp vector_plus_a
    ; TODO measure lit/litc more common, inline tail.

; FETCH/STORE -----------------------------------------------

DEF 0, "!", store: ; (na-) store n at address a.
    ; pop addr into scratch:
    _ lda L x, sta W, lda H x, sta W+1, inx
    _ ldy #0, lda L x, sta (W) y ; store n.lo.
    _ iny,    lda H x, sta (W) y ; store n.hi.
    _ inx, rts ; drop n, return.

DEF 0, "@", fetch: ; (a-n) fetch n from a.
    ; move addr into scratch:
    _ lda L x, sta W, lda H x, sta W+1
    _ ldy #0, lda (W) y, sta L x ; fetch n.lo.
    _ iny,    lda (W) y, sta H x ; fetch n.hi.
    rts

DEF 0, "C!", c_store: ; (ca-) store c at a.
    ; as an optimization, keep H in place and move L.
    lda L+0,x   ; L: ..{ll}cc   H:  .. hh 00
    sta H-1,x   ;    .. ll cc      {ll}hh 00
    lda L+1,x   ;    .. ll{cc}      ll hh 00
    sta (H-1,x) ;    .. ll cc      {ll hh}00
    _ inx, inx, rts ; drop c and a.

DEF 0, "C@", c_fetch: ; (a-c) fetch c from a.
    lda L+0,x   ; L: ..{ll}   H:  .. hh
    sta H-1,x   ;    .. ll       {ll}hh
    lda (H-1,x) ;    .. ll       {ll hh}
    jmp put_a

; BASIC ARITHMETIC ------------------------------------------

DEF 0, "2-", two_minus: ; (n-n) subtract 2.
    _ dec L x, bne one_minus, dec H x
DEF 0, "1-", one_minus: ; (n-n) subtract 1.
    _ dec L x, bne :+, dec H x
:   rts

DEF 0, "2+", two_plus: ; (n-n) add 2.
    _ inc L x, bne one_plus, inc H x
DEF 0, "1+", one_plus: ; (n-n) add 1.
    _ inc L x, bne :+, inc H x
:   rts

DEF 0, "4/", four_div: ; (n-n) signed right shift.
    jsr two_div
DEF 0, "2/", two_div: ; (n-n)
    _ lda #$80, cmp H x ; carry = H.7
    _ ror H x, ror L x, rts

DEF 0, "4*", four_times: ; (n-n) left shift.
    jsr two_times
DEF 0, "2*", two_times: ; (n-n)
    _ asl L x, rol H x, rts

DEF 0, "+", plus: ; (nn-n) addition.
    clc
    _ lda L+0 x, adc L+1 x, sta L+1 x
    _ lda H+0 x, adc H+1 x, sta H+1 x
    _ inx, rts

; INPUT/OUTPUT ----------------------------------------------

DEF 0, "LINE", line: ; (-) fill input buffer.
    _ lda #<Tib, sta InPtr, lda #>Tib, sta InPtr+1
@retry:
    jsr cr ; move to next line.
@empty:
    _ ldy #0, sty InLen, sty InLen+1
    jmp @wait
@store:
    _ ldy InLen, cpy #TibCap, beq @wait ; buffer full?
    _ sta Tib y, inc InLen
@echo:
    jsr emit_a
@wait:
    jsr key_a
    _ cmp #27, beq @retry   ; escape?
    _ cmp #127, bne @next   ; not a backspace?
    _ dec InLen, bmi @empty ; start of buffer?
    _ lda #8, jsr emit_a    ; move cursor back.
    _ jsr space             ; erase character.
    _ lda #8, bne @echo     ; move cursor back.
@next:
    _ cmp #13, bne @store   ; not a return?
    ; done, fallthrough into:

DEF 0, "SPACE", space: ; (-) type a space.
    lda #' '
    jmp emit_a

abort: ; stub main
    jsr page ; clear bg, start nmi, start main
:   jsr line
    jmp :-
