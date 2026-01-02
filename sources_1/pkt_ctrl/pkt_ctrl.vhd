library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;  

entity pkt_ctrl is
    Generic (
        data_width : natural;
        -- TODO: add correct clock handling (see requirements)
        timeout_cycles : natural := 100000  -- 1 ms with 100Mhz clock
    );
    Port ( clk : in std_logic;
           rst : in std_logic;
           fr_start : in STD_LOGIC;  -- SPI IF: `fr_start`
           fr_end : in STD_LOGIC;    -- SPI IF: `fr_end`
           fr_err : in STD_LOGIC;    -- SPI IF: `fr_err`
           data_out : in STD_LOGIC_VECTOR(data_width - 1 downto 0);  -- SPI IF: `data_out`
           add_res : in STD_LOGIC_VECTOR(data_width - 1 downto 0);   -- AU
           mul_res : in STD_LOGIC_VECTOR(data_width - 1 downto 0);   -- AU
           data_in : out STD_LOGIC_VECTOR(data_width - 1 downto 0);  -- SPI IF: `data_in`
           wr_data : out STD_LOGIC;       -- SPI IF: `load_data`
           data_fr1 : out STD_LOGIC_VECTOR(data_width - 1 downto 0); -- AU
           data_fr2 : out STD_LOGIC_VECTOR(data_width - 1 downto 0); -- AU
           we_data_fr1 : out STD_LOGIC;   -- AU
           we_data_fr2 : out STD_LOGIC);  -- AU
end pkt_ctrl;

architecture Behavioral of pkt_ctrl is
    
    -- FSM and states definitions
    type state_type is (s0_wait1, s1_receiv1, s2_wait2, s3_receiv2);
    signal next_state, present_state : state_type;
    
    -- Signal declaration
    signal timeout_cnt : unsigned(16 downto 0) := (others => '0');
    
begin
    -- SEQUENTIAL PART
    -- state update
    process (clk)
        begin
            if rising_edge(clk) then
                -- handle reset and timeout
                if (rst = '1') or (timeout_cnt = 99999) then
                    present_state <= s0_wait1;
                    timeout_cnt <= (others => '0');
                else
                    -- timeout counter
                    if (present_state = s2_wait2) or (present_state = s3_receiv2) then
                        timeout_cnt <= timeout_cnt + 1;
                    else
                        timeout_cnt <= (others => '0');
                    end if;
                    -- fsm state switch
                    present_state <= next_state;
                end if;
            end if;
        end process;
        
    -- COMBINATIONAL PART
    -- the logic behind state changing for each state
    process (present_state, fr_start, fr_end, fr_err, add_res, mul_res)
        begin
            -- if no "special event", then stay at current state
            next_state <= present_state;
            wr_data <= '0';  -- set default to avoid latch
            we_data_fr1 <= '0';  -- set default to avoid latch
            we_data_fr2 <= '0';  -- set default to avoid latch
            
            -- cases for ths FSM
            case present_state is 
                when s0_wait1 =>
                    -- waiting for first frame
                    -- Load mul_res to be ready for transmission  
                    we_data_fr1 <= '0';
                    we_data_fr2 <= '0';
                    wr_data <= '1';
                    data_in <= mul_res;  -- previous mul result
                    
                    if fr_start = '1' then
                        next_state <= s1_receiv1;
                    end if;
                    
                when s1_receiv1 =>
                    -- receiving first packet in both streams
                    we_data_fr1 <= '1';  -- latch first input
                    we_data_fr2 <= '0';
                    wr_data <= '0';

                    -- if there is an error in the frame, handle
                    -- else when frame ends, move to next state
                    if fr_err = '1' then
                        next_state <= s0_wait1;
                    elsif fr_end = '1' then
                        next_state <= s2_wait2;
                    end if;
                    
                when s2_wait2 =>
                    -- wait for both streams to get data (next frame)
                    -- Load add_res to be ready for transmission
                    we_data_fr1 <= '0';
                    we_data_fr2 <= '0';
                    wr_data <= '1';
                    data_in <= add_res;  -- previous add result
                    
                    if fr_start = '1' then
                        next_state <= s3_receiv2;
                    end if;
                    
                when s3_receiv2 =>
                    -- receiving data in both streams
                    -- data from AU should have mul result
                    we_data_fr1 <= '0';
                    we_data_fr2 <= '1';  -- latch second input
                    wr_data <= '0'; 

                    -- if frame error, handle
                    -- else wait for end of frame
                    if fr_err = '1' then
                        next_state <= s2_wait2;
                    elsif fr_end = '1' then
                        next_state <= s0_wait1;
                    end if;
                     
            end case;
                
        end process;
        
        -- Handling of the `data_out` signal
        data_fr1 <= data_out;
        data_fr2 <= data_out;

end Behavioral;
