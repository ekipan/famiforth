
.include "common.s" ; macros and overview.

; -- STACK --

DEF 0, "-1", ; (-n)
neg_one: _ lda #$ff
push_na: _ ldy #$ff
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

DEF 0, "OVER", over: ; (ab-aba) duplicate 2nd item.
    dex
    _ lda L+2 x, sta L+0 x, lda H+2 x, sta H+2 x
    rts

; -- FETCH/STORE --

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

; -- ARITHMETIC --

DEF 0, "2-", two_minus: ; (n-n) subtract 2.
    _ jsr one_minus
DEF 0, "1-", one_minus: ; (n-n) subtract 1.
    _ lda L x, bne @l
    _ dec H x, @l: dec L x, rts

DEF 0, "2+", two_plus: ; (n-n) add 2.
    _ inc L x, bne one_plus, inc H x
DEF 0, "1+", one_plus: ; (n-n) add 1.
    _ inc L x, bne @rts, inc H x, @rts: rts

DEF 0, "4/", four_div: ; (n-n) signed right shift.
    jsr two_div
DEF 0, "2/", two_div: ; (n-n)
    _ lda H x, cmp #$80 ; carry = H.7
    _ ror H x, ror L x, rts

DEF 0, "4*", four_times: ; (n-n) left shift.
    _ asl L x, rol H x
DEF 0, "2*", two_times: ; (n-n)
    _ asl L x, rol H x, rts

DEF 0, "+", plus: ; (nn-n) add.
    clc
    _ lda L+0 x, adc L+1 x, sta L+1 x
    _ lda H+0 x, adc H+1 x, sta H+1 x
    _ inx, rts

DEF 0, "-", minus: ; (nn-n) subtract.
    sec
    _ lda L+1 x, sbc L+0 x, sta L+1 x
    _ lda H+1 x, sbc H+0 x, sta H+1 x
    _ inx, rts

; -- LINE INPUT --

DEF 0, "LINE", line: ; (-) fill input buffer.
    _ lda #<Tib, sta InPtr, lda #>Tib, sta InPtr+1
@retry:
    jsr cr ; move to next line.
@sol:
    _ ldy #0, sty InLen, sty InLen+1, beq @wait
@bsp:
    _ dec InLen, bmi @sol ; start of line?
    _ lda #8, jsr emit_a, jsr space ; cursor back, erase.
    _ lda #8, bne @echo   ; cursor back again.
@store:
    _ ldy InLen, cpy #TibCap, beq @wait ; buffer full?
    _ sta Tib y, inc InLen
@echo:
    jsr emit_a
@wait:
    jsr key_a
    _ cmp #27, beq @retry ; escape?
    _ cmp #127, beq @bsp  ; backspace?
    _ cmp #13, bne @store ; not a return?
DEF 0, "SPACE", space: ; (-) type a space.
    lda #' '
    jmp emit_a

; -- WORD PARSE --

DEF 0, "LEX", lex: ; (-au) cut the next word from the buffer.
    _ ldy #0, clv ; throughout: y=0, v=end-of-buffer?
@skip:
    _ jsr @chomp, bvs :+, bcc @skip
:   _ jsr @push, bvs :+, ldy #0      ; ( aword )
@scan:
    _ jsr @chomp, bvs :+, bcs @scan
:   _ jsr @push, jsr over, jmp minus ; ( aword ulen )

@chomp: ; in: y=0, v=0.  out: v, InLen--, InPtr++, c.
    _ lda InLen, bne @l, lda InLen+1, bne @h
    _ bit @rts, @rts: rts  ; set v if empty. (rts = %01100000)
    _ @h: dec InLen+1, @l: dec InLen ; 16b decrement.
    _ lda (InPtr) y
    _ inc InPtr, bne :+, inc InPtr+1
:   _ cmp #' '+1, rts      ; clear c if whitespace.

@push: ; ( -- adjusted-InPtr ), doesn't mutate v.
    _ lda InPtr, ldy InPtr+1, jsr push_ya
    _ bvs @rts, jmp one_minus ; unchomped address.

; -- MAIN LOOP --

abort: ; stub main
    jsr page ; clear bg and start nmi
:   jsr line
    jmp :-
