library IEEE;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity arith_unit is
    generic (
        data_width : natural := 16
    );
    port (
        clk         : in  std_logic;
        data_fr1    : in  std_logic_vector(data_width-1 downto 0);
        we_data_fr1 : in  std_logic;
        data_fr2    : in  std_logic_vector(data_width-1 downto 0);
        we_data_fr2 : in  std_logic;
        add_res     : out std_logic_vector(data_width-1 downto 0);
        mul_res     : out std_logic_vector(data_width-1 downto 0);
        res_en_add  : in  std_logic;
        res_en_mul  : in  std_logic
    );
end arith_unit;

architecture Behavioral of arith_unit is
    -- signals to perform numeric_std operations
    -- these signals store the values of std_logic inputs
    signal a_sgn, b_sgn     : signed (data_width-1 downto 0) := (others => '0');
    signal s_aux            : signed (data_width downto 0);
    signal m_init, m_scaled : signed (data_width*2-1 downto 0);
    
    -- edge detection signals for write enables
    signal re_det_we_fr1_out : std_logic;
    signal re_det_we_fr2_out : std_logic;

    -- constants for saturation (default for 16 b)
    constant POS_SAT : signed (data_width-1 downto 0) := to_signed(32767, data_width);
    constant NEG_SAT : signed (data_width-1 downto 0) := to_signed(-32768, data_width);
begin
    -- INSTANCES OF USED MODULES
    
    -- RE det, we_data_fr1
    re_det_we_fr1 : entity work.rising_edge_detector(Behavioral)
        port map (
            sig_in => we_data_fr1,
            clk => clk,
            sig_out => re_det_we_fr1_out
        );
    
    -- RE det, we_data_fr2
    re_det_we_fr2 : entity work.rising_edge_detector(Behavioral)
        port map (
            sig_in => we_data_fr2,
            clk => clk,
            sig_out => re_det_we_fr2_out
        );
    
    -- SEQUENTIAL PART
    -- input operands processing with FF
    operands_ff : process (clk)
        -- here i need to use rising edge because of the shifting
        -- of the input data from serialiser, in the rest of this 
        -- module the data is stable (thanks to this)
        begin
            if rising_edge(clk) then
                -- Capture data only on rising edge of write enable
                if re_det_we_fr1_out = '1' then
                    a_sgn <= signed(data_fr1);
                end if;
                if re_det_we_fr2_out = '1' then
                    b_sgn <= signed(data_fr2);
                end if;
            end if;
        end process;

    out_results : process (clk)
        begin
            if rising_edge(clk) then
                -- update results only when new operands are written
                if res_en_add = '1' then
                    -- sum overflow and processing
                    if s_aux > resize(POS_SAT, data_width+1) then
                        add_res <= x"7FFF";
                    elsif s_aux < resize(NEG_SAT, data_width+1) then
                        add_res <= x"8000";        
                    else 
                        add_res <= std_logic_vector(resize(s_aux,data_width));
                    end if;
                -- end if;
                -- if res_en_mul = '1' then
                    -- product overflow and processing
                    if m_scaled > resize(POS_SAT, data_width+8) then
                        mul_res <= x"7FFF";
                    elsif m_scaled < resize(NEG_SAT, data_width+8) then
                        mul_res <= x"8000";        
                    else
                        mul_res <= std_logic_vector(resize(m_scaled,data_width));
                    end if;
                end if;
            end if;
        end process;

    -- COMBINATIONAL PART
    -- arithmetic operations
    s_aux <= resize(a_sgn, data_width+1) + resize(b_sgn, data_width+1);
    m_init <= a_sgn * b_sgn;
    m_scaled <= shift_right(m_init, data_width/2);

end Behavioral;