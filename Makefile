# Motion black box on the STM32F446RE (NUCLEO-F446RE), running on Baton.
#
#   make                build build/O2/black_box.elf (and .bin, .lst, .map)
#   make flash          build and flash over SWD (probe-rs)
#   make monitor        open the command line at 115200 baud (tio; quit with Ctrl-t q)
#   make graph          fetch the saved knock from the board and draw it
#   OPT=0               optimisation level (default 2)
#
# Needs arm-none-eabi-gcc, probe-rs, tio and python3. Baton is a git submodule:
#   git submodule update --init

CC      := arm-none-eabi-gcc
OBJCOPY := arm-none-eabi-objcopy
OBJDUMP := arm-none-eabi-objdump
OPT     ?= 2
BUILD   := build
NAME    := black_box
CHIP    := STM32F446RE

CPU     := -mcpu=cortex-m4 -mthumb -mfloat-abi=soft
INCS    := -Isrc -Isrc/faults -Ilib/core -Ilib/devices -Ibaton/include -Ibaton/src -Iboard/cmsis
CFLAGS  := $(CPU) -ffreestanding -fno-builtin -ffunction-sections -fdata-sections \
           -Wall -Wextra -g -O$(OPT) -MMD -MP -DSTM32F446xx $(INCS)
LDFLAGS := $(CPU) -T board/linker.ld -nostdlib -Wl,--gc-sections

SRCS    := $(wildcard src/*.c src/faults/*.c lib/core/*.c lib/devices/*.c) \
           $(wildcard baton/src/*.c) baton/port/port_cm4.c
OBJS    := $(patsubst %.c,$(BUILD)/O$(OPT)/%.o,$(SRCS)) $(BUILD)/O$(OPT)/board/startup.o
OUT     := $(BUILD)/O$(OPT)
ELF     := $(OUT)/$(NAME).elf

PORT    ?= $(firstword $(wildcard /dev/tty.usbmodem*))

.PHONY: all flash monitor graph clean
all: $(ELF)

baton/include/baton.h:
	@echo "Baton is missing: run git submodule update --init"; exit 1

# Everything goes in a folder per -O level, so switching level rebuilds it.
$(BUILD)/O$(OPT)/%.o: %.c | baton/include/baton.h
	@mkdir -p $(dir $@)
	@printf '  CC      %s\n' "$<"
	@$(CC) $(CFLAGS) -c $< -o $@

$(BUILD)/O$(OPT)/board/startup.o: board/startup.s
	@mkdir -p $(dir $@)
	@$(CC) $(CPU) -c $< -o $@

$(ELF): $(OBJS) board/linker.ld
	@$(CC) $(LDFLAGS) -Wl,-Map=$(OUT)/$(NAME).map $(OBJS) -o $@
	@$(OBJCOPY) -O binary $@ $(OUT)/$(NAME).bin
	@$(OBJDUMP) -d -S $@ > $(OUT)/$(NAME).lst
	@printf '  BIN     %s\n' "$(NAME).bin  (-O$(OPT))"

flash: $(ELF)
	@probe-rs download --chip $(CHIP) --protocol swd --connect-under-reset \
		--verify --reset --disable-progressbars $(ELF)

monitor:
	@test -n "$(PORT)" || { echo "no /dev/tty.usbmodem* found: is the board plugged in?"; exit 1; }
	@tio -b 115200 $(PORT); rc=$$?; stty sane 2>/dev/null; exit $$rc

graph:
	@python3 tools/graph.py

clean:
	rm -rf $(BUILD)

-include $(OBJS:.o=.d)
