LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all; -- Required for abs() and SIGNED type

ENTITY top_level IS
  PORT (
    -- Clock and Reset
    MAX10_CLK1_50 : IN  STD_LOGIC; -- 50 MHz clock
    KEY0          : IN  STD_LOGIC; -- Active-low reset button
    
    -- I2C (for ADXL345)
    I2C1_SCL      : INOUT STD_LOGIC; -- Correct Pin: AB15
    I2C1_SDA      : INOUT STD_LOGIC; -- Correct Pin: V11
    
    -- Mode control pins
    I2C_MODE_CS   : OUT   STD_LOGIC; -- Correct Pin: AB16
    I2C_ADDR_SEL  : OUT   STD_LOGIC; -- Correct Pin: V12
    
    -- LEDs
    LEDR          : OUT STD_LOGIC_VECTOR(9 DOWNTO 0);
    
    -- 7-Segment Displays
    HEX0          : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
    HEX1          : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
    HEX2          : OUT STD_LOGIC_VECTOR(6 DOWNTO 0)
  );
END top_level;

ARCHITECTURE rtl OF top_level IS

  COMPONENT data_processor IS
    PORT (
      clk           : IN  STD_LOGIC;
      reset_n       : IN  STD_LOGIC;
      sda           : INOUT STD_LOGIC;
      scl           : INOUT STD_LOGIC;
      angle_x_out   : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
      angle_y_out   : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
      debug_ack_error : OUT STD_LOGIC
    );
  END COMPONENT;
  
  COMPONENT led_driver IS
    PORT (
      signed_angle_in : IN  STD_LOGIC_VECTOR(7 DOWNTO 0); 
      led_out         : OUT STD_LOGIC_VECTOR(9 DOWNTO 0)
    );
  END COMPONENT;

  COMPONENT ssd_controller IS
    PORT (
      binary_angle_in   : IN  STD_LOGIC_VECTOR(7 DOWNTO 0);
      hex2_out          : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
      hex1_out          : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
      hex0_out          : OUT STD_LOGIC_VECTOR(6 DOWNTO 0)
    );
  END COMPONENT;

  -- Internal Signals
  SIGNAL reset_n_s : STD_LOGIC;
  SIGNAL angle_x_s         : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL angle_y_s         : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL angle_x_abs_s     : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL angle_x_signed    : SIGNED(7 DOWNTO 0);
  SIGNAL debug_error_s     : STD_LOGIC; -- For the error latch

BEGIN

  -- 1. Set the Accelerometer Mode Pins
  I2C_MODE_CS  <= '1'; -- '1' = Enable I2C mode
  I2C_ADDR_SEL <= '0'; -- '0' = Select 0x53 address
  
  -- 2. Reset and Angle Logic
  reset_n_s <= KEY0;
  angle_x_signed <= SIGNED(angle_x_s);
  angle_x_abs_s  <= STD_LOGIC_VECTOR(abs(angle_x_signed));

  -- 3. Instantiate the Data Processor
  U1_Data_Processor : data_processor
    PORT MAP (
      clk             => MAX10_CLK1_50,
      reset_n         => reset_n_s,
      sda             => I2C1_SDA,
      scl             => I2C1_SCL,
      angle_x_out     => angle_x_s,
      angle_y_out     => angle_y_s,
      debug_ack_error => debug_error_s -- Catch the error
    );

  -- 4. Instantiate the LED Driver
  U2_LED_Driver : led_driver
    PORT MAP (
      signed_angle_in => angle_x_s,
      led_out         => LEDR      -- (10-bit to 10-bit)
    );

  -- 5. Instantiate the 7-Segment Display Controller
  U3_SSD_Controller : ssd_controller
    PORT MAP (
      binary_angle_in   => angle_x_abs_s,
      hex2_out          => HEX2,
      hex1_out          => HEX1,
      hex0_out          => HEX0
    );
END rtl;