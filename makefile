# Developer's makefile: 'make build' builds build/lua/lua; 'make test' builds
# build/testes/testes (with ltests.h) and runs the suite, or one file with TEST=name

.RECIPEPREFIX := $() $()

FEATURES= \
        -DLUA_C99_MATHLIB \
        -DGRIT_COMPAT_IPAIRS \
        -DGRIT_COMPAT_GETN \
        -DGRIT_COMPAT_NUMFMT \
        -DGRIT_COMPAT_GLM \
        -DGRIT_POWER_DEFER_OLD \
        -DGRIT_POWER_DEFER \
        -DGRIT_POWER_NAMESPACE_SEL \
        -DGRIT_POWER_COMPOUND \
        -DGRIT_POWER_INTABLE \
        -DGRIT_POWER_TABINIT \
        -DGRIT_POWER_SAFENAV \
        -DGRIT_POWER_CCOMMENT \
        -DGRIT_POWER_IFEXPR \
        -DGRIT_POWER_LAMBDA \
        -DGRIT_POWER_LITERAL \
        -DGRIT_POWER_JOAAT \
        -DGRIT_POWER_EACH \
        -DGRIT_POWER_INSPECT \
        -DGRIT_POWER_STRICT \
        -DGRIT_POWER_UTF8X \
        -DGRIT_POWER_WOW \
        -DGRIT_POWER_READONLY \
        -DGRIT_POWER_CHRONO \
        -DGRIT_POWER_BLOB \
        -DGRIT_POWER_BUDGET \
        -DGRIT_POWER_GCPACE \
        -DGRIT_POWER_ALLOWANCE \
        -DGRIT_POWER_CONTINUE \
        -DGRIT_POWER_IMPORT \
        -DGRIT_POWER_FASTCALL \
        -DGRIT_POWER_FINDSPLIT \
        -DGRIT_POWER_TABLEX \
        -DGRIT_POWER_CHECKHOOK \
        -DGRIT_POWER_COHOOK \
        -DGRIT_POWER_GAMELUA \
        -DGRIT_POWER_SANDBOX \
        -DGRIT_POWER_UNDUMPHOOK \
        -DGRIT_POWER_LIBS \
        -DGRIT_POWER_TASK \
        -DGRIT_POWER_INTERP \
        -DGRIT_POWER_STRBUF \
        -DGRIT_POWER_STDEXT \
        -DGRIT_POWER_COALESCE \
        -DGRIT_POWER_DEFAULTS \
        -DGRIT_POWER_SWITCH \
        -DLUA_EXT_ITERATION \
        -DLUA_EXT_ITOA

WARNINGS= -Wall -Wfatal-errors -Wextra -Wshadow -Wundef -Wwrite-strings -Wredundant-decls -Wdisabled-optimization -Wdouble-promotion -Wmissing-declarations -Wconversion -Wdeclaration-after-statement -Wmissing-prototypes -Wnested-externs -Wstrict-prototypes -Wc++-compat -Wold-style-definition
CFLAGS= -std=c99 -O2 -DLUA_USE_POSIX -DLUA_USE_DLOPEN $(WARNINGS) $(FEATURES) -I. -isystem cglm/include -MMD -MP
LDLIBS= -lm -ldl -rdynamic
SRC= lapi lcode lctype ldebug ldo ldump lfunc lgc llex lmem lobject lopcodes lparser lstate lstring ltable ltm lundump lvm lzio ltests lglm lauxlib lbaselib ldblib liolib lmathlib loslib ltablib lstrlib lutf8lib loadlib lcorolib ltasklib linit ljson ljsonlib lmsgpack lmsgpacklib lua
TEST= all

build: build/lua/lua

export PATH := $(HOME)/.elan/bin:$(PATH)

test: build/testes/testes
        @command -v lake > /dev/null || { echo "make test needs Lean: see https://lean-lang.org/install"; exit 1; }
        ! grep -nw axiom *.lean
        lake build $(basename $(wildcard *.lean))
        lake exe vectors
        cd testes && ulimit -S -s 1100 && ../build/testes/testes -W $(TEST:.lua=).lua

build/testes/%.o: CFLAGS+= -DLUA_USER_H='"ltests.h"' -Og -g

.SECONDEXPANSION:

build/lua/lua build/testes/testes: $$(patsubst %,$$(@D)/%.o,$(SRC))
        $(CC) -o $@ $^ $(LDLIBS)

build/%.o: $$(notdir $$*).c makefile
        @mkdir -p $(@D)
        $(CC) $(CFLAGS) -c -o $@ $<

-include $(wildcard build/*/*.d)

.PHONY: build test
