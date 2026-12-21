
## A noninteractive demo and in-progress kb/tty drivers so
## far. Hopes: a fast, fun NES Forth akin to durexForth.
#:
## You'll need this software:
CA65 ?= ca65 ## 6502 assembler, in the cc65 suite.
LD65 ?= ld65 ## and its linker.
MESEN ?= Mesen ## NES emulator with debugging features.
#:
## Build targets:

O ?= o/ff.nes  ## rom image:
LDOPT ?= --dbgfile $@.dbg -Ln $@.lbl -m $@.map
LDIN ?= nes.ld o/main.o o/font.o o/forth.o

$(O): $(LDIN) o/.dir  ## (default)
	$(LD65) -o $@ -C $(LDIN) $(LDOPT)

CAOPT ?= -g -l $@.lst

o/%.o: %.s o/.dir
	$(CA65) -o $@ $< $(CAOPT)

o/.dir:
	# Try "make help" next for some info.
	mkdir -p o; touch o/.dir

#:
.PHONY: all clean help run ##

all: $(O)

run: $(O)  ## try "make run" to load into Mesen. [!]
	$(MESEN) $< 2> >(grep -v "^Fontconfig warning" >&2) &

clean:     ## remove o directory.
	$(RM) -r o

help:
	@awk '/^\S/&&/##/; /^#:/{print""}' Makefile ||:
