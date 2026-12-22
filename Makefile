
## A noninteractive demo and in-progress kb/tty drivers so
## far. Hopes: a fast, fun NES Forth akin to durexForth.
#:
## You'll need this software:
CA65 ?= ca65 ##    6502 assembler, in the cc65 suite.
LD65 ?= ld65 ##    and its linker.
MESEN ?= Mesen ##  NES emulator with debugging features.
## If you have nix, type `nix-shell` to install them.
#:
O ?= o/ff.nes         ## rom file name, built from:
LDIN ?= nes.ld o/forth.o o/nes.o o/font.o ##
LDOPT ?= --dbgfile $@.dbg -Ln $@.lbl -m $@.map
CAOPT ?= -g -l $@.lst

all: $(O)             ## default target:

o/.dir:
	# Try "make help" next for some info.
	mkdir -p o; touch o/.dir

o/forth.o: common.s
o/nes.o: common.s
o/%.o: %.s o/.dir
	$(CA65) -o $@ $(CAOPT)  $<

$(O): $(LDIN) o/.dir  ## linked rom.
	$(LD65) -o $@ $(LDOPT)  -C $(LDIN)

#:
.PHONY: all clean help run  ## other jobs:

run: $(O)  ## try "make run" to load into Mesen. [!]
	# uses bash process redirection.
	$(MESEN) $< 2> >(grep -v "^Fontconfig warning" >&2) &

clean:     ## remove o directory.
	$(RM) -r o

help:      ## show this help.
	@awk '/^\S/&&/##/; /^#:/{print""}' Makefile ||:
