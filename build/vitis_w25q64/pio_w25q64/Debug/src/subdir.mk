################################################################################
# Automatically-generated file. Do not edit!
################################################################################

# Add inputs and outputs from these tool invocations to the build variables 
LD_SRCS += \
../src/lscript.ld 

C_SRCS += \
../src/board_spi.c \
../src/main.c \
../src/pio.c \
../src/w25q64_demo.c 

OBJS += \
./src/board_spi.o \
./src/main.o \
./src/pio.o \
./src/w25q64_demo.o 

C_DEPS += \
./src/board_spi.d \
./src/main.d \
./src/pio.d \
./src/w25q64_demo.d 


# Each subdirectory must supply rules for building sources it contributes
src/%.o: ../src/%.c
	@echo 'Building file: $<'
	@echo 'Invoking: ARM v7 gcc compiler'
	arm-none-eabi-gcc -DPIO_DEMO_W25Q64 -Wall -O0 -g3 -IE:/soc_pio-apb_soc_pio/build/pio_generated -c -fmessage-length=0 -MT"$@" -mcpu=cortex-a9 -mfpu=vfpv3 -mfloat-abi=hard -IE:/soc_pio-apb_soc_pio/build/vitis_w25q64/ax7020_pio/export/ax7020_pio/sw/ax7020_pio/standalone_a9/bspinclude/include -MMD -MP -MF"$(@:%.o=%.d)" -MT"$(@)" -o "$@" "$<"
	@echo 'Finished building: $<'
	@echo ' '


