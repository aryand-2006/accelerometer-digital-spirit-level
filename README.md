# Accelerometer-based Digital Spirit Level

A hardware-based digital spirit level implemented on the **DE10-Lite FPGA board** using VHDL. The system reads the onboard **ADXL345 accelerometer** over I2C, computes the tilt angle in real time, and displays it numerically on the seven-segment displays and as a directional LED bar graph.

Built as a course project (EE232) at the Indian Institute of Technology Goa.

**Team:** Aryan Dachepally, Ayush, Bal Kishan Kaswan, Battula Rajesh

## Overview

A spirit level checks whether a surface is level (horizontal) or plumb (vertical) — traditionally with a bubble in a vial of liquid. This project replaces the bubble with a synchronous sequential circuit: the FPGA continuously polls the onboard accelerometer, filters and scales the reading, and reports the exact tilt angle, which is useful anywhere precise tilt matters — construction/alignment, vehicle inclinometers, drone/robot balancing, and similar applications.

## Features

- Real-time tilt sensing via I2C polling of the onboard ADXL345
- Custom I2C master FSM running at 100 kHz, modified to disable clock stretching for ADXL345 compatibility
- Dedicated FSM for sensor init/read sequencing and angle scaling
- Numeric angle readout on the seven-segment displays (binary → BCD → 7-seg)
- Directional LED bar graph (5 LEDs per side) showing tilt magnitude and direction
- Modular VHDL design — each function is its own component

## How It Works

### Tilt Measurement & Scaling

The ADXL345 reports acceleration due to gravity as a 10-bit signed value following:

```
A = 1g × sin(θ)
```

`data_processor.vhd` reads the raw 10-bit X/Y values and right-shifts by 2 bits (÷4) to fit an 8-bit range. This is why the displayed value tops out around **62–64** near θ = 90° instead of reaching 90 — it's the correct, expected output of this scaling, not a bug:

| Tilt Angle (θ) | sin(θ) | SSD Output |
|---|---|---|
| 0° | 0 | 0 |
| 30° | 0.50 | ~32 |
| 40° | 0.64 | ~41 |
| 50° | 0.76 | ~49 |
| 60° | 0.86 | ~55 |
| 70° | 0.94 | ~60 |
| 80° | 0.98 | ~63 |
| 90° | 1.00 | ~64 |

### System Architecture

```mermaid
flowchart LR
    ADXL["ADXL345<br/>Accelerometer"] <-->|SDA / SCL| I2C["i2c_master.vhd"]
    I2C --> DP["data_processor.vhd"]
    DP -->|"8-bit angle (signed)"| LED["led_driver.vhd"]
    DP -->|"8-bit angle (abs)"| SSD["ssd_controller.vhd"]
    LED --> LEDR["LEDR[9:0]\nbar graph"]
    SSD --> HEX["HEX0 / HEX1 / HEX2\n7-segment displays"]

    subgraph TOP["top_level.vhd"]
        DP
        LED
        SSD
    end
```

`data_processor` internally instantiates `i2c_master`; `top_level` wires the clock, reset, and accelerometer mode pins, and instantiates `data_processor`, `led_driver`, and `ssd_controller`.

| File | Description |
|---|---|
| [`src/top_level.vhd`](src/top_level.vhd) | Top-level entity. Drives the ADXL345 mode-select pins, wires the 50 MHz clock and reset, and connects the other three modules together. |
| [`src/data_processor.vhd`](src/data_processor.vhd) | FSM that initializes the ADXL345 (power control + data format registers), repeatedly reads the X/Y data registers over I2C, and scales the raw reading to an 8-bit angle. |
| [`src/i2c_master.vhd`](src/i2c_master.vhd) | Generic I2C master driver (100 kHz). Based on the open-source implementation referenced below, with clock stretching disabled to fix a freeze caused by ADXL345 incompatibility. |
| [`src/ssd_controller.vhd`](src/ssd_controller.vhd) | Converts the 8-bit binary angle to BCD and decodes it to drive the three seven-segment displays. |
| [`src/led_driver.vhd`](src/led_driver.vhd) | Maps the signed angle to a 10-LED bar graph — right tilt lights `LEDR[4:0]`, left tilt lights `LEDR[9:5]`. |

## Hardware Requirements

| | |
|---|---|
| Board | Terasic DE10-Lite (Intel MAX10 FPGA) |
| Sensor | ADXL345 accelerometer (onboard) |
| SCL | `PIN_AB15` |
| SDA | `PIN_V11` |
| CS_n (mode select) | `PIN_AB16` — driven HIGH to force I2C mode (not SPI) |
| Address select | `PIN_V12` — driven LOW to select the `0x53` I2C address |

These are board-specific pins hardwired in `top_level.vhd`, and differ from the general-purpose GPIO header pins.

## Getting Started

### Prerequisites
- Intel Quartus Prime (Lite Edition works fine)
- A DE10-Lite board with USB-Blaster drivers installed

### Installation

```bash
git clone https://github.com/<your-username>/accelerometer-digital-spirit-level.git
cd accelerometer-digital-spirit-level
```

### Build & Program
1. Open Quartus Prime → **New Project Wizard** → target device family **MAX 10**, part **10M50DAF484C7G**.
2. Add all five files from [`src/`](src/) to the project.
3. Set `top_level` as the top-level entity.
4. Assign pins (Pin Planner):
   - `MAX10_CLK1_50`, `KEY0`
   - `I2C1_SCL` → `PIN_AB15`, `I2C1_SDA` → `PIN_V11`
   - `I2C_MODE_CS` → `PIN_AB16`, `I2C_ADDR_SEL` → `PIN_V12`
   - `LEDR[9:0]`, `HEX0`, `HEX1`, `HEX2`
5. Compile (Analysis & Synthesis → Fitter → Assembler), then program the board via the **Programmer** tool using the generated `.sof`.

## Usage

1. **Power on / reset** — press `KEY0`. With the board flat, the displays read `000` and all LEDs are off.
2. **Tilt right** — `LEDR[0]` through `LEDR[4]` light up sequentially as the angle increases; the displays count up.
3. **Tilt left** — `LEDR[5]` through `LEDR[9]` light up sequentially; the displays show the magnitude (always positive).
4. **Near 90°** — the display saturates around 62–64, which is expected (see [Tilt Measurement & Scaling](#tilt-measurement--scaling)).

### Demo

| Flat (0°) | Tilted (~90°, reads 64) |
|---|---|
| ![Board flat, display reads 000](docs/images/board_idle_flat.jpg) | ![Board tilted, display reads 064](docs/images/board_tilted_64deg.jpg) |

## Design Optimizations

Three hardware issues came up during development:

- **I2C clock-stretching freeze** — the FSM froze waiting indefinitely for the clock line to release. Fixed by disabling clock stretching in `i2c_master.vhd` and enforcing a strict 100 kHz clock.
- **Pin assignment mismatch** — the onboard accelerometer is hardwired to `PIN_AB15` (SCL) / `PIN_V11` (SDA), distinct from the general-purpose GPIO headers initially targeted.
- **Sensor mode configuration** — the ADXL345 didn't respond until `CS_n` (`PIN_AB16`) was explicitly driven HIGH, forcing I2C mode instead of SPI.

## Future Enhancements

- True angle conversion (arcsin) instead of the raw scaled value
- VGA "bubble" level display (planned but not completed due to time constraints)
- X/Y-axis toggle for selecting which axis is displayed

## References

- I2C Master VHDL base implementation: [forum.digikey.com/t/i2c-master-vhdl](https://forum.digikey.com/t/i2c-master-vhdl/12797)
- Terasic DE10-Lite User Manual

## Contributing

This was a course project, but feel free to open an issue or PR if you spot something worth improving.

## License

This project is licensed under the MIT License — see [LICENSE](LICENSE).

## Acknowledgments

- I2C master driver adapted from the DigiKey TechForum reference implementation above
- AI assistance (GitHub references, Gemini) used during development, per the project report
