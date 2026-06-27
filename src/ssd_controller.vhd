LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

--For BCD conversion, it converts an 8-bit number (0-255) into three 7-segment digits.
ENTITY ssd_controller IS
    PORT (
        -- Input: 8-bit unsigned binary number.
        binary_angle_in : IN  STD_LOGIC_VECTOR(7 DOWNTO 0); 
        
        -- Outputs: Separate 7-bit cathode patterns for each display (Active-Low)
        hex2_out  : OUT STD_LOGIC_VECTOR(6 DOWNTO 0); -- Hundreds digit
        hex1_out  : OUT STD_LOGIC_VECTOR(6 DOWNTO 0); -- Tens digit
        hex0_out  : OUT STD_LOGIC_VECTOR(6 DOWNTO 0)  -- Ones digit
    );
END ssd_controller;

ARCHITECTURE rtl OF ssd_controller IS

    -- Internal signals for the 3 BCD digits
    SIGNAL huns_bcd : STD_LOGIC_VECTOR(3 DOWNTO 0);
    SIGNAL tens_bcd : STD_LOGIC_VECTOR(3 DOWNTO 0);
    SIGNAL ones_bcd : STD_LOGIC_VECTOR(3 DOWNTO 0);
    
    -- Helper function to convert BCD to 7-segment (active-low)
    FUNCTION bcd_to_7seg (bcd_digit : STD_LOGIC_VECTOR(3 DOWNTO 0))
    RETURN STD_LOGIC_VECTOR IS
        VARIABLE segments : STD_LOGIC_VECTOR(6 DOWNTO 0);
		  
    BEGIN
        -- Segments are: g, f, e, d, c, b, a
        CASE bcd_digit IS
            WHEN "0000" => segments := "1000000"; -- 0
            WHEN "0001" => segments := "1111001"; -- 1
            WHEN "0010" => segments := "0100100"; -- 2
            WHEN "0011" => segments := "0110000"; -- 3
            WHEN "0100" => segments := "0011001"; -- 4
            WHEN "0101" => segments := "0010010"; -- 5
            WHEN "0110" => segments := "0000010"; -- 6
            WHEN "0111" => segments := "1111000"; -- 7
            WHEN "1000" => segments := "0000000"; -- 8
            WHEN "1001" => segments := "0010000"; -- 9
            WHEN OTHERS => segments := "1111111"; -- Off
        END CASE;
        RETURN segments;
    END FUNCTION bcd_to_7seg;

BEGIN

    -- Binary to BCD Conversion (Combinatorial), this process runs whenever the input angle changes.
    PROCESS(binary_angle_in)
        VARIABLE angle_int : INTEGER RANGE 0 TO 255;
    BEGIN
        angle_int := TO_INTEGER(UNSIGNED(binary_angle_in));
        
        huns_bcd <= STD_LOGIC_VECTOR(TO_UNSIGNED(angle_int / 100, 4));
        tens_bcd <= STD_LOGIC_VECTOR(TO_UNSIGNED((angle_int REM 100) / 10, 4));
        ones_bcd <= STD_LOGIC_VECTOR(TO_UNSIGNED(angle_int REM 10, 4));
    END PROCESS;

    -- BCD to 7-Segment Decoding (Combinatorial) Concurrently drive the outputs based on the BCD signals
    hex2_out <= bcd_to_7seg(huns_bcd);
    hex1_out <= bcd_to_7seg(tens_bcd);
    hex0_out <= bcd_to_7seg(ones_bcd);

END rtl;