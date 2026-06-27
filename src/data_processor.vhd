LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all; -- Use for SIGNED types

ENTITY data_processor IS
  PORT (
    clk           : IN  STD_LOGIC; -- 50MHz main clock
    reset_n       : IN  STD_LOGIC; -- Active-low reset
    sda           : INOUT STD_LOGIC;
    scl           : INOUT STD_LOGIC;
    angle_x_out   : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
    angle_y_out   : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
    debug_ack_error : OUT STD_LOGIC
  );
END data_processor;

ARCHITECTURE logic OF data_processor IS

  -- 1. Component declaration
  COMPONENT i2c_master IS
    GENERIC (
      input_clk : INTEGER := 50_000_000;
      bus_clk   : INTEGER := 100_000 -- Use 100kHz for stability
    );
    PORT (
      clk       : IN    STD_LOGIC;
      reset_n   : IN    STD_LOGIC;
      ena       : IN    STD_LOGIC;
      addr      : IN    STD_LOGIC_VECTOR(6 DOWNTO 0);
      rw        : IN    STD_LOGIC;
      data_wr   : IN    STD_LOGIC_VECTOR(7 DOWNTO 0);
      busy      : OUT   STD_LOGIC;
      data_rd   : OUT   STD_LOGIC_VECTOR(7 DOWNTO 0);
      ack_error : BUFFER STD_LOGIC;
      sda       : INOUT STD_LOGIC;
      scl       : INOUT STD_LOGIC
    );
  END COMPONENT;

  -- 2. ADXL345 Constants
  CONSTANT ADXL_ADDR        : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1010011"; -- 0x53
  CONSTANT REG_POWER_CTL    : STD_LOGIC_VECTOR(7 DOWNTO 0) := X"2D";
  CONSTANT REG_DATA_FORMAT  : STD_LOGIC_VECTOR(7 DOWNTO 0) := X"31"; -- NEW
  CONSTANT REG_DATA_START   : STD_LOGIC_VECTOR(7 DOWNTO 0) := X"32"; -- Start at DATAX0
  CONSTANT VAL_MEASURE_ON   : STD_LOGIC_VECTOR(7 DOWNTO 0) := X"08";
  CONSTANT VAL_10BIT_MODE   : STD_LOGIC_VECTOR(7 DOWNTO 0) := X"08"; -- NEW (Sets FULL_RES bit)

  -- 3. State machine (Corrected Handshake Logic)
  TYPE t_state IS (
    S_IDLE,
    
    -- Init Sequence
    S_INIT_REG_START,    -- Send 0x2D command
    S_INIT_REG_WAIT_BUSY, -- Wait for busy=1
    S_INIT_REG_WAIT_ACK,  -- Wait for busy=0 (handshake)
    
    S_INIT_FORMAT_START,  -- NEW STATE
    S_INIT_FORMAT_WAIT_BUSY, -- NEW STATE
    S_INIT_FORMAT_WAIT_ACK,  -- NEW STATE
    
    S_INIT_VAL_START,    -- Send 0x08 command
    S_INIT_VAL_WAIT_BUSY, -- Wait for busy=1
    S_INIT_VAL_WAIT_ACK,  -- Wait for busy=0 (handshake)
    S_INIT_STOP,         -- Send STOP
    S_INIT_STOP_WAIT,    -- Wait for busy=0 (finished)
    
    S_POLL_DELAY,
    
    -- Read Sequence
    S_READ_PTR_START,    -- Send 0x32 command
    S_READ_PTR_WAIT_BUSY, -- Wait for busy=1
    S_READ_PTR_WAIT_ACK,  -- Wait for busy=0 (handshake)
    S_READ_RPT_START,    -- Send Repeated Start (Read)
    S_READ_RPT_WAIT_BUSY, -- Wait for busy=1
    S_READ_RPT_WAIT_ACK,  -- Wait for busy=0 (handshake)
    S_READ_X0_WAIT_BUSY,  -- Wait for busy=1
    S_READ_X0_WAIT_ACK,   -- Wait for busy=0 (handshake)
    S_READ_X1_WAIT_BUSY,
    S_READ_X1_WAIT_ACK,
    S_READ_Y0_WAIT_BUSY,
    S_READ_Y0_WAIT_ACK,
    S_READ_Y1_START,     -- This is the last byte, ena=0
    S_READ_Y1_WAIT_BUSY,
    S_READ_Y1_WAIT_ACK,
    S_READ_STOP_WAIT,
    
    S_PROCESS
  );
  SIGNAL state : t_state;

  -- 4. I2C Master control signals
  SIGNAL i2c_ena_s    : STD_LOGIC := '0';
  SIGNAL i2c_addr_s   : STD_LOGIC_VECTOR(6 DOWNTO 0) := (OTHERS => '0');
  SIGNAL i2c_rw_s     : STD_LOGIC := '0';
  SIGNAL i2c_data_wr_s: STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
  SIGNAL i2c_busy_s   : STD_LOGIC;
  SIGNAL i2c_data_rd_s: STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL i2c_ack_err_s: STD_LOGIC;

  -- 5. Data storage signals
  SIGNAL data_x0 : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL data_x1 : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL data_y0 : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL data_y1 : STD_LOGIC_VECTOR(7 DOWNTO 0);
  SIGNAL raw_x   : SIGNED(9 DOWNTO 0);
  SIGNAL raw_y   : SIGNED(9 DOWNTO 0);
  
  -- Delay counter
  SIGNAL delay_cnt : INTEGER RANGE 0 TO 500_000 := 0; -- 10ms delay
  
  -- Debug latch
  SIGNAL ack_error_latch : STD_LOGIC := '0';

BEGIN

  -- 7. Instantiate the I2C Master
  U_i2c_master : i2c_master
    PORT MAP (
      clk       => clk,
      reset_n   => reset_n,
      ena       => i2c_ena_s,
      addr      => i2c_addr_s,
      rw        => i2c_rw_s,
      data_wr   => i2c_data_wr_s,
      busy      => i2c_busy_s,
      data_rd   => i2c_data_rd_s,
      ack_error => i2c_ack_err_s,
      sda       => sda,
      scl       => scl
    );

  -- 8. Main FSM
  PROCESS (clk, reset_n)
  BEGIN
    IF reset_n = '0' THEN
      state           <= S_IDLE;
      delay_cnt       <= 0;
      i2c_ena_s       <= '0';
      ack_error_latch <= '0';
      raw_x           <= (OTHERS => '0');
      raw_y           <= (OTHERS => '0');
      
    ELSIF rising_edge(clk) THEN
      
      -- Latch the I2C error if it ever happens
      IF i2c_ack_err_s = '1' THEN
        ack_error_latch <= '1';
      END IF;
      
      CASE state IS

        WHEN S_IDLE =>
            state <= S_INIT_REG_START;

        -- == INIT SEQUENCE ==
        WHEN S_INIT_REG_START =>
            i2c_ena_s     <= '1';
            i2c_addr_s    <= ADXL_ADDR;
            i2c_rw_s      <= '0';
            i2c_data_wr_s <= REG_POWER_CTL;
            state         <= S_INIT_REG_WAIT_BUSY;
        
        WHEN S_INIT_REG_WAIT_BUSY =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_INIT_REG_WAIT_ACK;
            END IF;
            
        WHEN S_INIT_REG_WAIT_ACK =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                state <= S_INIT_FORMAT_START; -- Go to new state
            END IF;

        -- == NEW STATES TO SET DATA FORMAT ==
        WHEN S_INIT_FORMAT_START =>
            i2c_ena_s     <= '1';
            i2c_addr_s    <= ADXL_ADDR;
            i2c_rw_s      <= '0';
            i2c_data_wr_s <= REG_DATA_FORMAT;
            state         <= S_INIT_FORMAT_WAIT_BUSY;
            
        WHEN S_INIT_FORMAT_WAIT_BUSY =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_INIT_FORMAT_WAIT_ACK;
            END IF;
            
        WHEN S_INIT_FORMAT_WAIT_ACK =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                state <= S_INIT_VAL_START; -- Now go to set measure bit
            END IF;
        -- == END OF NEW STATES ==

        WHEN S_INIT_VAL_START =>
            i2c_ena_s     <= '1';
            i2c_addr_s    <= ADXL_ADDR;
            i2c_rw_s      <= '0';
            i2c_data_wr_s <= VAL_MEASURE_ON;
            state         <= S_INIT_VAL_WAIT_BUSY;
            
        WHEN S_INIT_VAL_WAIT_BUSY =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_INIT_VAL_WAIT_ACK;
            END IF;
            
        WHEN S_INIT_VAL_WAIT_ACK =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                state <= S_INIT_STOP;
            END IF;
        
        WHEN S_INIT_STOP =>
            i2c_ena_s <= '0'; -- Drop ena to trigger STOP
            state     <= S_INIT_STOP_WAIT;
            
        WHEN S_INIT_STOP_WAIT =>
            IF i2c_busy_s = '0' THEN -- Wait for master to be ready
                state <= S_POLL_DELAY;
            END IF;

        -- == DELAY ==
        WHEN S_POLL_DELAY =>
          IF delay_cnt = 500_000 THEN -- 10ms
            delay_cnt <= 0;
            state     <= S_READ_PTR_START;
          ELSE
            delay_cnt <= delay_cnt + 1;
          END IF;
          
        -- == READ SEQUENCE ==
        WHEN S_READ_PTR_START =>
            i2c_ena_s     <= '1';
            i2c_addr_s    <= ADXL_ADDR;
            i2c_rw_s      <= '0';
            i2c_data_wr_s <= REG_DATA_START;
            state         <= S_READ_PTR_WAIT_BUSY;
            
        WHEN S_READ_PTR_WAIT_BUSY =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_READ_PTR_WAIT_ACK;
            END IF;
            
        WHEN S_READ_PTR_WAIT_ACK =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                state <= S_READ_RPT_START;
            END IF;
            
        WHEN S_READ_RPT_START =>
            i2c_ena_s     <= '1';
            i2c_addr_s    <= ADXL_ADDR;
            i2c_rw_s      <= '1'; -- Read
            state         <= S_READ_RPT_WAIT_BUSY;
            
        WHEN S_READ_RPT_WAIT_BUSY =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_READ_RPT_WAIT_ACK;
            END IF;
            
        WHEN S_READ_RPT_WAIT_ACK =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                state <= S_READ_X0_WAIT_BUSY;
            END IF;

        WHEN S_READ_X0_WAIT_BUSY =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_READ_X0_WAIT_ACK;
            END IF;
            
        WHEN S_READ_X0_WAIT_ACK =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                data_x0 <= i2c_data_rd_s;
                state   <= S_READ_X1_WAIT_BUSY;
            END IF;

        WHEN S_READ_X1_WAIT_BUSY =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_READ_X1_WAIT_ACK;
            END IF;

        WHEN S_READ_X1_WAIT_ACK =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                data_x1 <= i2c_data_rd_s;
                state   <= S_READ_Y0_WAIT_BUSY;
            END IF;

        WHEN S_READ_Y0_WAIT_BUSY =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_READ_Y0_WAIT_ACK;
            END IF;
            
        WHEN S_READ_Y0_WAIT_ACK =>
            i2c_ena_s <= '1'; -- Keep ena high
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                data_y0 <= i2c_data_rd_s;
                state   <= S_READ_Y1_START;
            END IF;

        WHEN S_READ_Y1_START =>
            i2c_ena_s <= '0'; -- Drop ena for LAST byte (NACK)
            state     <= S_READ_Y1_WAIT_BUSY;

        WHEN S_READ_Y1_WAIT_BUSY =>
            IF i2c_busy_s = '1' THEN -- Wait for master to start
                state <= S_READ_Y1_WAIT_ACK;
            END IF;
            
        WHEN S_READ_Y1_WAIT_ACK =>
            IF i2c_busy_s = '0' THEN -- Wait for handshake
                data_y1 <= i2c_data_rd_s;
                state   <= S_READ_STOP_WAIT;
            END IF;

        WHEN S_READ_STOP_WAIT =>
            IF i2c_busy_s = '0' THEN -- Wait for master to be ready
                state   <= S_PROCESS;
            END IF;

        -- == PROCESS ==
        WHEN S_PROCESS =>
          -- Combine bytes into 10-bit signed values
          -- Note: ADXL345 is little-endian,
          -- so {data_x1, data_x0} is the correct order.
          -- data_x1(1 DOWNTO 0) are the 2 MSBs, data_x0 are the 8 LSBs
          raw_x <= SIGNED(data_x1(1 DOWNTO 0) & data_x0);
          raw_y <= SIGNED(data_y1(1 DOWNTO 0) & data_y0);
          
          -- Loop back to polling
          state <= S_POLL_DELAY;
          
      END CASE;
    END IF;
  END PROCESS;

  -- 9. "Scale" to 8-bit binary angle
  -- This truncation effectively divides by 4,
  -- scaling the 10-bit range (-512 to +511)
  -- to an 8-bit range (-128 to +127).
  angle_x_out <= STD_LOGIC_VECTOR(raw_x(9 DOWNTO 2));
  angle_y_out <= STD_LOGIC_VECTOR(raw_y(9 DOWNTO 2));
  
  -- 10. Assign debug LED
  debug_ack_error <= ack_error_latch;

END logic;