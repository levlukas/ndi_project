library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use ieee.numeric_std.all;

entity project_tb is
    -- entity is empty, testbench has no inputs nor outputs
end project_tb;

architecture testbench of project_tb is

---------DATA TYPES---------
-- SPI IF as records
type t_SPI_MOSI is record
    SCLK : std_logic;
    CS_b : std_logic;
    MOSI : std_logic;
end record;

type t_SPI_MISO is record
    MISO : std_logic;
end record;

----------SIGNALS & CONSTANTS---------
-- tb constants
constant c_CLK_PER    : time := 10 ns; -- 100 MHz
constant c_SCLK_PER   : time := 1  us; -- 1 MHz
constant data_width   : natural := 16;

-- TB control signals
signal rst         : std_logic;
signal run_clk_gen : std_logic; 

-- DUT input & output signals
signal dut_mosi : t_SPI_MOSI;
signal dut_miso : t_SPI_MISO;
signal clk, SCLK : std_logic;

---------FUNCTIONS & PROCEDURES---------
procedure wait_clk (n_clks : natural) is
begin
    for i in 1 to n_clks loop
        wait until rising_edge(clk);
    end loop;
end procedure wait_clk;

-- ANALYTICAL SUMMATION (Q8.8)
function q88_add(a, b : integer) return integer is
    variable r : integer;
begin
    r := a+b;
    -- overflow
    if r > 32767 then
        return 32767;
    elsif r < -32768 then
        return -32768;
    else
        return r;
    end if;
end function;

-- ANALYTICAL MULTIPLICATION (Q8.8)
function q88_mul(a, b : integer) return integer is
    variable product : integer;
    variable r : integer;
begin
    product := a * b;
    -- Truncate towards zero (match hardware behavior)
    if product >= 0 then
        r := product / 256;
    else
        r := (product / 256) - 1;  -- Adjust for truncation towards zero
    end if;
    -- overflow
    if r > 32767 then
        return 32767;
    elsif r < -32768 then
        return -32768;
    else
        return r;
    end if;
end function;

-- CHECK FUNCTION
procedure check_results(constant a,b : in integer;
                        constant fr_1,fr_2 : in integer) is 
begin
    -- check sum
    if fr_1 /= q88_add(a,b) then
        report "Addition error: got " & integer'image(fr_1) & 
               ", expected " & integer'image(q88_add(a,b))
            severity error;
    else
        report "Addition correct:  got " & integer'image(fr_1) & 
               ", expected " & integer'image(q88_add(a,b))
            severity note;
    end if;
    
    -- check mul
    if fr_2 /= q88_mul(a,b) then
        report "Multiplication error: got " & integer'image(fr_2) & 
               ", expected " & integer'image(q88_mul(a,b))
            severity error;
    else
        report "Multiplication correct: got " & integer'image(fr_2) & 
               ", expected " & integer'image(q88_mul(a,b))
            severity note;
    end if;
end procedure;

-- BFM SPI MASTER
procedure send_frame(constant data_in  : in  integer;
                     variable data_out : out integer;
                     
                     signal spi_mosi   : out t_SPI_MOSI;
                     signal spi_miso   : in  t_SPI_MISO) is
variable data2send, data_rcv : std_logic_vector(data_width-1 downto 0);
begin
    data2send := std_logic_vector(to_signed(data_in, data_width));
    spi_mosi.cs_b <= '0';
    -- transmit LSB first (specification)
    for idx in 0 to data_width-1 loop
        wait for c_SCLK_PER/2;
        spi_mosi.sclk <= '0';
        -- Master sets output signal on SCLK falling edge
        spi_mosi.mosi <= data2send(idx);
        wait for c_SCLK_PER/2;
        spi_mosi.sclk <= '1';
        -- Master samples input data on SCLK rising edge
        data_rcv(idx) := spi_miso.miso;
    end loop;
    wait for c_SCLK_per/2;
    spi_mosi.cs_b <= '1';
    data_out := to_integer(signed(data_rcv));
end procedure;

-- TESTCASE
procedure tc_1 (signal spi_mosi : out t_SPI_MOSI;
                signal spi_miso : in  t_SPI_MISO) is
    variable fr_1, fr_2 : integer;  -- frame parsable variable
    begin        
        -- send first packet and report (no calc. output expected)
        send_frame(5000, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(6345, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        report "MOSI: FR1 : 5000 FR2 : 6345";
        report "MISO: FR1 : " & integer'image(fr_1) & 
               " FR2 : " & integer'image(fr_2);
        check_results(0,0,fr_1,fr_2);

        -- send second packet and report (calc output from previous pkt)
        send_frame(32767, fr_1, spi_mosi, spi_miso);  -- 32767 <=> x"7fff"
        wait for c_SCLK_per*2;
        send_frame(32767, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        report "MOSI: FR1 : 32767 FR2 : 32767";
        report "MISO: FR1 : " & integer'image(fr_1) & 
               " FR2 : " & integer'image(fr_2);
        check_results(5000,6345,fr_1,fr_2);
               
        send_frame(2000, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(1340, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        report "MOSI: FR1 : 2000 FR2 : 1340";
        report "MISO: FR1 : " & integer'image(fr_1) & 
               " FR2 : " & integer'image(fr_2);
        check_results(32767,32767,fr_1,fr_2);
               
        send_frame(-500, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(334, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        report "MOSI: FR1 : -500 FR2 : 334";
        report "MISO: FR1 : " & integer'image(fr_1) & 
               " FR2 : " & integer'image(fr_2);
        check_results(2000,1340,fr_1,fr_2);

        send_frame(0, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(0, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        report "MOSI: FR1 : 0 FR2 : 0";
        report "MISO: FR1 : " & integer'image(fr_1) & 
               " FR2 : " & integer'image(fr_2);
        check_results(-500,334,fr_1,fr_2);

        -- TODO: enable this
        -- check for 1st pkt calc. output
        -- if fr_1 /= 11000 then
        --     report "chyba souctu" severity error;
        -- end if; 
    end procedure;

begin
    ----------------------------------------------------------------------------------
    -- instance of component
    i_dut : entity work.aau(Behavioral)
        generic map (
            data_width => data_width,
            max_chunk_no => 16
        )    
        port map (
            clk => clk,
            CS_b => dut_mosi.cs_b,
            SCLK => dut_mosi.sclk,
            MOSI => dut_mosi.mosi,
            MISO => dut_miso.miso
            -- data_fr1
            -- data_fr2
            -- add_res => add_res,
            -- mul_res => mul_res,
            -- we_data_fr1 => we_data_fr1,
            -- we_data_fr2 => we_data_fr2
        );
    
    ----------------------------------------------------------------------------------
    -- clk gen by BFM
    p_clk_bfm : process
        begin
            if run_clk_gen = '1' then
                clk <= '0';
                wait for c_CLK_PER/2;
                clk <= '1';
                wait for c_CLK_PER/2;  
            else
                wait until run_clk_gen = '1';
            end if;
        end process;

    -- generator for the SCLK
    p_sclk_gen : process 
        begin
            SCLK <= '0';
            wait for c_SCLK_PER/2;
            SCLK <= '1';
            wait for c_SCLK_PER/2;
        end process;    
    
    -- main stimulus
    p_stimuli : process 
        variable tmp : integer;
    begin
        -- initial signal assignment
        dut_mosi.cs_b <= '1';
        dut_mosi.sclk <= '1';
        -- start clock generator
        run_clk_gen <= '1';
        -- reset sequence (asynchronous reset)
--        rst <= '1';
--        wait_clk(10);
--        rst <= '0';
--        wait_clk(10);

        -- Run tests --
        --send_frame(100, tmp, dut_mosi, dut_miso); 
        --report "Result is " & integer'image(tmp);

        tc_1(dut_mosi, dut_miso);

        wait_clk(10);
        -- kill clock generator to stop simulation
        run_clk_gen <= '0';
        report "Simulation done" severity note;
        wait;
    end process;
    
    
end testbench;