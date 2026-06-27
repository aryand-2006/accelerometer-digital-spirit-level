LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY led_driver IS
    PORT (
        -- Input: An 8-bit SIGNED angle.
        -- Assumes a range like -90 to +90
        signed_angle_in : IN STD_LOGIC_VECTOR(7 DOWNTO 0); 
        
        -- Output: To the 10 LEDs (LEDR[9..0])
        -- LEDs are Active-High ('1' = ON)
        led_out         : OUT STD_LOGIC_VECTOR(9 DOWNTO 0)
    );
END led_driver;

ARCHITECTURE rtl OF led_driver IS
    
    -- Internal signal to hold the integer value of the angle
    SIGNAL angle_int : INTEGER RANGE -128 TO 127;

BEGIN

    -- Convert the 8-bit signed vector into an integer
    angle_int <= TO_INTEGER(SIGNED(signed_angle_in));

    -- This process is combinatorial. It runs whenever 'angle_int' changes.
    PROCESS(angle_int)
        VARIABLE num_leds : INTEGER RANGE 0 TO 5;
    BEGIN
        
        -- Default: All LEDs OFF
        led_out <= (OTHERS => '0');
        
        IF (angle_int > 0) THEN
            -- TILT RIGHT: Use LEDs 4 down to 0
            -- map the angle range 1-45 to 1-5 LEDs
            -- (angle_int + 8) / 9 gives: 1-9 -> 1 LED, 10-18 -> 2 LEDs, etc.
            num_leds := (angle_int + 8) / 9;
            
            -- Keep 'num_leds' from going over 5
            IF (num_leds > 5) THEN
                num_leds := 5;
            END IF;

            CASE num_leds IS
                WHEN 1 =>
                    led_out(4 DOWNTO 0) <= "10000";
                WHEN 2 =>
                    led_out(4 DOWNTO 0) <= "11000";
                WHEN 3 =>
                    led_out(4 DOWNTO 0) <= "11100";
                WHEN 4 =>
                    led_out(4 DOWNTO 0) <= "11110";
                WHEN 5 =>
                    led_out(4 DOWNTO 0) <= "11111";
                WHEN OTHERS =>
                    led_out(4 DOWNTO 0) <= "00000";
            END CASE;
            
        ELSIF (angle_int < 0) THEN
            -- TILT LEFT: Use LEDs 5 up to 9
            -- We do the same logic, but on the absolute value
            num_leds := (abs(angle_int) + 8) / 9;

            IF (num_leds > 5) THEN
                num_leds := 5;
            END IF;

            CASE num_leds IS
                WHEN 1 =>
                    led_out(9 DOWNTO 5) <= "10000";
                WHEN 2 =>
                    led_out(9 DOWNTO 5) <= "11000";
                WHEN 3 =>
                    led_out(9 DOWNTO 5) <= "11100";
                WHEN 4 =>
                    led_out(9 DOWNTO 5) <= "11110";
                WHEN 5 =>
                    led_out(9 DOWNTO 5) <= "11111";
                WHEN OTHERS =>
                    led_out(9 DOWNTO 5) <= "00000";
            END CASE;
            
        ELSE
            -- ANGLE IS 0: All LEDs are off (already set by default)
            led_out <= (OTHERS => '0');
        END IF;

    END PROCESS;

END rtl;