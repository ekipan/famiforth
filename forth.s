
.include "defs.s" ; intro, globals, DEF and _ macros.

; -- STACK --

sense: ; (n-) set z if top-of-stack was zero.
    _ inx, lda L-1 x, ora H-1 x, rts

pull2: ; (nn-) move values from parameter stack to scratch.
    _ lda L x, sta W+2, lda H x, sta W+3, inx
pull: ; (n-) move one value, but also leave in y:a.
    _ lda L x, ldy H x, inx, sta W, sty W+1, rts

; 6502 requires fixed zp addresses for indirect addressing.
; tradeoff: could keep TOS always fixed. inx changes from
; drop to nip and push_ya and friends get awkward.

DEF 0, "-1" ; (-n) push -1 to stack.
neg_one: _ lda #$ff
push_na: _ ldy #$ff ; jump here for negative y:a value.
push_ya: _ dex      ; open a slot on the stack.
put_ya:  _ sta L x, sty H x, rts ; store value.

DEF 0, "0" ; (-n) push zero.
zero:   _ lda #0
push_a: _ dex
put_a:  _ ldy #0, sta L x, sty H x, rts

DEF 0, "1" ; (-n) push one.
one:    _ lda #1, jmp push_a

DEF 0, "DROP", drop: ; (p-) remove. TODO state-smart compile.
    _ inx, rts

DEF 0, "DUP", dup: ; (p-pp) duplicate.
    _ lda L x, ldy H x, jmp push_ya

DEF 0, "NIP", nip: ; (pq-q) remove under.
    _ lda L x, ldy H x, inx, jmp put_ya

DEF 0, "OVER", over: ; (pq-pqp) duplicate under.
    _ lda L+1 x, ldy H+1 x, jmp push_ya

DEF 0, "SWAP", swap: ; (pq-qp) rearrange.
    _ lda L+0 x, ldy L+1 x, sty L+0 x, sta L+1 x
    _ lda H+0 x, ldy H+1 x, sty H+0 x, sta H+1 x
    rts

DEF 0, "R>", r_from: ; (p~)(-p) rstack to pstack.
    _ pla, sta W, pla, sta W+1        ; retaddr -> scratch.
    _ dex, pla, sta L x, pla, sta H x ; tor -> tos.
    _ jmp rts_thru_w                  ; adjust, return.

DEF 0, ">R", to_r: ; (p-)(~p) pstack to rstack.
    _ pla, sta W, pla, sta W+1
    _ lda H x, pha, lda L x, pha, inx ; tos -> tor.
    _ jmp rts_thru_w

; eg: _ jsr litc, .byte $12, ...
DEF 0, "LITC", litc: ; (-c) fetch byte after caller.
    _ pla, sta W, pla, sta W+1
    ; open a pstack slot, fetch, clear high byte.
    _ dex, ldy #1, lda (W) y, sta L x, dey, sty H x
    _ inc W, bne :+, inc W+1 ; skip fetched value.
rts_thru_w:
:   _ inc W, bne :+, inc W+1 ; manually rts adjust,
:   jmp (W) ; and vector back to caller.

; 6502 jsr instruction quirk leaves one less then the actual
; return address on the machine stack, needs adjusted.

; eg: _ jsr lit, .word $3456, ...
DEF 0, "LIT", lit: ; (-n) fetch value after caller.
    _ pla, sta W, pla, sta W+1
    _ dex
    _ ldy #1, lda (W) y, sta L x
    _ iny,    lda (W) y, sta H x
    ; W += 3: 2b value, 1b rts adjust.
    _ clc, lda #3, adc W, sta W, bcc :+, inc W+1
:   jmp (W)

; -- FETCH/STORE --

DEF 0, "!", store: ; (na-) store n at address a.
    _ jsr pull ; move a to W.
    _ ldy #0, lda L x, sta (W) y ; store n.lo.
    _ iny,    lda H x, sta (W) y ; store n.hi.
    _ inx, rts ; drop n, return.

DEF 0, "@", fetch: ; (a-n) fetch n from a.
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

DEF 0, "+", plus: ; (nn-n) n3 = n1 + n2.
    clc
    _ lda L+0 x, adc L+1 x, sta L+1 x
    _ lda H+0 x, adc H+1 x, sta H+1 x
    _ inx, rts

DEF 0, "-", minus: ; (nn-n) n3 = n1 - n2.
    sec
    _ lda L+1 x, sbc L+0 x, sta L+1 x
    _ lda H+1 x, sbc H+0 x, sta H+1 x
    _ inx, rts

; -- INPUT/OUTPUT --

DEF 0, "TYPE", type: ; (au-) type a string. TODO
    _ inx, jsr c_fetch
    _ lda L x, inx, jmp emit_a

DEF 0, "LINE", line: ; (-) fill input buffer.
    _ lda #<Tib, sta InPtr, lda #>Tib, sta InPtr+1
@return:
    jsr cr ; move to next line.
@sol:
    _ ldy #0, sty InLen, sty InLen+1, beq @wait
@bsp:
    _ dec InLen, bmi @sol ; start of line?
    _ lda #8, jsr emit_a, jsr space ; cursor back, erase.
    _ lda #8, bne @echo   ; cursor back again.
@store:
    .assert TibCap < 256, error
    _ ldy InLen, cpy #TibCap, beq @wait ; buffer full?
    _ sta Tib y, inc InLen
@echo:
    jsr emit_a
@wait:
    jsr key_a
    _ cmp #27,  beq @return ; escape?
    _ cmp #127, beq @bsp    ; backspace?
    _ cmp #13,  bne @store  ; not a return?
DEF 0, "SPACE", space: ; (-) type a space.
    lda #' '
    jmp emit_a

; -- WORD PARSE --

DEF 0, "LEX", lex: ; (-au) cut the next word from the buffer.
    _ ldy #0, clv ; throughout: y=0, v=end-of-buffer?
@skip:
    _ jsr @chomp, bvs :+, bcc @skip
:   _ jsr @push, ldy #0 ; ( aword ) [n0]
@scan:
    _ jsr @chomp, bvs :+, bcs @scan
:   _ jsr @push, jsr over, jmp minus ; ( aword ulen )

; [n0] tradeoff: `bvs zero` after `jsr @push` would save
; ~160c/buffer at the cost of 2c/word. needs measuring.

@chomp: ; in: y=0 v.  out: v c InLen InPtr.
    ; if empty: set v and return.
    _ lda InLen, bne @l, lda InLen+1, bne @h
    _ bit @rts, @rts: rts ; %01100000
    ; else: InLen-- InPtr++, clear c if whitespace.
    _ @h: dec InLen+1, @l: dec InLen
    _ lda (InPtr) y ; need y=0 from caller.
    _ inc InPtr, bne :+, inc InPtr+1
:   _ cmp #' '+1, rts

@push: ; ( -- adjusted-InPtr ), doesn't mutate v.
    _ lda InPtr, ldy InPtr+1, jsr push_ya
    _ bvs @rts, jmp one_minus ; unchomped address.

; -- TEXT INTERPRETER --

; notate name tokens with (m) since (n) is already taken for
; signed numbers: ( aword ulen -- xt nt -1 | aword ulen 0 )
find: ; (au-xm1/au0) find xt nt, or 0 if not found. TODO
    jmp zero

is_immediate: ; (m-f) TODO
    _ inx, jmp zero

DEF 0, "INTERPRET", interpret: ; (*-*) interpret one word.
    _ jsr lex, jsr dup, jsr sense, beq @eol
    _ jsr find, jsr sense, beq @not_in_dict
    _ jsr is_immediate, jsr sense, bne @execute
    _ lda State, bne compile_cm
DEF 0, "EXECUTE", @execute: ; (*x-*) jump to code.
    _ jsr pull, jmp (W)

@eol:
    _ inx ; ( end-of-buffer 0 ) drop
    ; leave one item to check both overflow and underflow w/
    ; the n flag. subtract interpreter's 3 slots used above.
    _ cpx #$ff-(Depth-3), bcc @overflow ; TODO verify/debug
    _ inx
    _ lda #'o', jsr emit_a
    _ lda #'k', jsr emit_a
    _ jsr line, jmp interpret

@overflow:
    _ lda #'V', jsr emit_a, jmp abort

@not_in_dict: ; TODO parse numbers.
    _ lda #'D', jsr emit_a, jmp abort

; -- INITIALIZATION --

cold: ; entrypoint after hardware reset.
    ; TODO give reset to forth, extract 'init' from hw side.
    jsr page  ; clear bg and start nmi.
DEF 0, "ABORT", abort: ; reset pstack then quit.
    ldx #0
DEF 0, "QUIT", quit: ; main: reset rstack, start interpreting.
    _ lda #$fe, ldy #0
:   _ sta $100 y, iny, bne :-
    _ stx W, ldx $ff, txs, ldx W
    _ jsr :+, jmp abort ; safety push in case user >r etc.
:   jsr line
:   _ jsr interpret, jmp :-

; -- COMPILER --

compile_cm:
    _ inx, rts
