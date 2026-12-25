
## The beginnings of what hopes to become:
## A fast, fun NES Forth akin to durexForth.
#:
## You'll need this software:
CA65 ?= ca65 ##    6502 assembler, in the cc65 suite,
LD65 ?= ld65 ##    and its linker. Tested with v2.18.
MESEN ?= Mesen ##  NES emulator with debugging features.
## If you have nix, type `nix-shell` to install them.
#:
all: o/ff.nes  ## default. artifacts go into o dir.

run: o/ff.nes  ## try "make run" to load into Mesen. [!]
	$(MESEN) $< 2> >(grep -v "^Fontconfig warning" >&2) &
# `Mesen &` reloads in-process: saves 2s start time
# plus rejiggering the debugger screens.

clean:         ## remove o directory.
	$(RM) -r o

help:          ## show this help.
	@awk '/^\S/&&/##/; /^#:/{print""}' Makefile ||:
#:
.PHONY: all clean help run

CAOPT ?= -g -l $@.lst
LDOPT ?= --dbgfile $@.dbg -Ln $@.lbl -m $@.map

o/.dir:
	# Try "make help" next for some info.
	mkdir -p o; touch o/.dir

o/forth.o: common.s
o/nes.o: common.s
o/%.o: %.s o/.dir
	$(CA65) -o $@ $(CAOPT)  $<

NESIN = nes.ld o/forth.o o/nes.o o/font.o  ##
o/ff.nes: $(NESIN) o/.dir  ## linked rom.
	$(LD65) -o $@ $(LDOPT)  -C $(NESIN)
