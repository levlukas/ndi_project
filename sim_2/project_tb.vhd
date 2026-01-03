library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use ieee.numeric_std.all;
use std.textio.all;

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

-- Test vector record
type t_test_vector is record
    input1 : integer;
    input2 : integer;
end record;

-- Test vector array (max 100 vectors per test case)
type t_vector_array is array (0 to 99) of t_test_vector;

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
    variable r : integer;
begin
    -- floor(product / 256)
    if a * b >= 0 then
        r := (a * b) / 256;
    else
        r := - ((-(a * b) + 255) / 256);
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

---------FILE I/O PROCEDURES---------
-- Read test vectors from file
-- Returns actual count in num_vectors (can be 1 to max_vectors)
-- {{{
procedure read_test_vectors(constant filename : in string;
                            constant max_vectors : in integer;
                            variable vectors : out t_vector_array;
                            variable num_vectors : out integer) is
    file test_file : text open read_mode is filename;
    variable line_var : line;
    variable input1, input2 : integer;
    variable i : integer := 0;
    variable status : boolean;
begin
    while not endfile(test_file) and i < max_vectors loop
        readline(test_file, line_var);
        if line_var'length > 0 then
            read(line_var, input1, status);
            if status then
                read(line_var, input2, status);
                if status then
                    vectors(i).input1 := input1;
                    vectors(i).input2 := input2;
                    i := i + 1;
                end if;
            end if;
        end if;
    end loop;
    file_close(test_file);
    num_vectors := i;  -- Actual count read
end procedure;

-- Write single line result to report
procedure write_result(file report_file : text;
                      constant in1, in2 : in integer;
                      constant out1, out2 : in integer;
                      constant exp1, exp2 : in integer) is
    variable line_var : line;
begin
    write(line_var, in1);
    write(line_var, HT);  -- tab
    write(line_var, in2);
    write(line_var, HT);
    write(line_var, out1);
    write(line_var, HT);
    write(line_var, out2);
    write(line_var, HT);
    write(line_var, exp1);
    write(line_var, HT);
    write(line_var, exp2);
    write(line_var, HT);
    if (out1 = exp1) and (out2 = exp2) then
        write(line_var, string'("PASS"));
    else
        write(line_var, string'("FAIL"));
    end if;
    writeline(report_file, line_var);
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
end procedure;  -- }}}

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
    end procedure;

---------AUTOMATED TEST CASE PROCEDURES---------
-- REQ_AAU_F_011: Fractional format test
procedure tc_f011_fractional(signal spi_mosi : out t_SPI_MOSI;
                             signal spi_miso : in  t_SPI_MISO;
                             signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_f011_fractional_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/format/tc_f011_fractional.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_F011_FRACTIONAL completed" severity note;
end procedure;

-- REQ_AAU_F_011: Negative numbers test
procedure tc_f011_negative(signal spi_mosi : out t_SPI_MOSI;
                           signal spi_miso : in  t_SPI_MISO;
                             signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_f011_negative_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/format/tc_f011_negative.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_F011_NEGATIVE completed" severity note;
end procedure;

-- REQ_AAU_F_011: Boundary values test
procedure tc_f011_boundary(signal spi_mosi : out t_SPI_MOSI;
                           signal spi_miso : in  t_SPI_MISO;
                             signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_f011_boundary_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/format/tc_f011_boundary.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_F011_BOUNDARY completed" severity note;
end procedure;

-- REQ_AAU_F_012: Rounding test
procedure tc_f012_rounding(signal spi_mosi : out t_SPI_MOSI;
                           signal spi_miso : in  t_SPI_MISO;
                             signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_f012_rounding_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/arithmetic/tc_f012_rounding.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_F012_ROUNDING completed" severity note;
end procedure;

-- REQ_AAU_F_013: Overflow addition test
procedure tc_f013_overflow_add(signal spi_mosi : out t_SPI_MOSI;
                               signal spi_miso : in  t_SPI_MISO;
                               signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_f013_overflow_add_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/arithmetic/tc_f013_overflow_add.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_F013_OVERFLOW_ADD completed" severity note;
end procedure;

-- REQ_AAU_F_013: Overflow multiplication test
procedure tc_f013_overflow_mul(signal spi_mosi : out t_SPI_MOSI;
                               signal spi_miso : in  t_SPI_MISO;
                               signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_f013_overflow_mul_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/arithmetic/tc_f013_overflow_mul.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_F013_OVERFLOW_MUL completed" severity note;
end procedure;

-- REQ_AAU_I_020: SPI frequency test (1 MHz)
procedure tc_i020_freq_1mhz(signal spi_mosi : out t_SPI_MOSI;
                            signal spi_miso : in  t_SPI_MISO;
                            signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_i020_freq_1mhz_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/interface/tc_i020_freq_1mhz.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_I020_FREQ_1MHZ completed" severity note;
end procedure;

-- REQ_AAU_I_021: LSB first bit ordering test
procedure tc_i021_lsb_first(signal spi_mosi : out t_SPI_MOSI;
                            signal spi_miso : in  t_SPI_MISO;
                            signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_i021_lsb_first_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/interface/tc_i021_lsb_first.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_I021_LSB_FIRST completed" severity note;
end procedure;

-- REQ_AAU_I_022: Incomplete frame (chunk_no /= 16)
procedure tc_i022_incomplete_frame(signal spi_mosi : out t_SPI_MOSI;
                                   signal spi_miso : in  t_SPI_MISO;
                                   signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_i022_incomplete_frame_report.txt", write_mode);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    -- "manual" test - send two cases of wrong no of chunks
    spi_mosi.CS_b <= '0'; -- initial cs_b low
    spi_mosi.MOSI <= '1';
    for i in 0 to 4 loop
        spi_mosi.SCLK <= '0';
        wait for c_SCLK_per/2;
        spi_mosi.SCLK <= '1';
        wait for c_SCLK_per/2;
    end loop;
    spi_mosi.MOSI <= '0';
    spi_mosi.CS_b <= '1'; -- sending 4x1
    wait for c_SCLK_per*2;
    send_frame(1234, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(256, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    -- final dummy packet to flush result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, 1234, 256, fr_1, fr_2, 
                 q88_add(1234, 256), q88_mul(1234, 256));

    spi_mosi.CS_b <= '0'; -- initial cs_b low
    spi_mosi.MOSI <= '1';
    for i in 0 to 24 loop
        spi_mosi.SCLK <= '0';
        wait for c_SCLK_per/2;
        spi_mosi.SCLK <= '1';
        wait for c_SCLK_per/2;
    end loop;
    spi_mosi.CS_b <= '1'; -- sending 24x1
    spi_mosi.MOSI <= '0';
    wait for c_SCLK_per*2;
    send_frame(5678, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(256, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    -- final dummy packet to flush result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, 5678, 256, fr_1, fr_2, 
                 q88_add(5678, 256), q88_mul(5678, 256));
    
    file_close(report_file);
    report "TC_I022_INCOMPLETE_FRAME completed" severity note;
end procedure;

-- REQ_AAU_I_023: Link restart (timeout)
procedure tc_i023_link_restart(signal spi_mosi : out t_SPI_MOSI;
                               signal spi_miso : in  t_SPI_MISO;
                               signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_i023_link_restart_report.txt", write_mode);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    send_frame(1234, fr_1, spi_mosi, spi_miso);
    wait for 1.2 ms;
    send_frame(5678, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(256, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    -- final dummy packet to flush result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    
    write_result(report_file, 5678, 256, fr_1, fr_2, 
                 q88_add(5678, 256), q88_mul(5678, 256));
    
    file_close(report_file);
    report "TC_I023_LINK_RESTART completed" severity note;
end procedure;

-- REQ_AAU_I_024: Packet order test (sum first, product second)
procedure tc_i024_packet_order(signal spi_mosi : out t_SPI_MOSI;
                               signal spi_miso : in  t_SPI_MISO;
                               signal rst_sig : out std_logic) is
    file report_file : text;
    variable vectors : t_vector_array;
    variable num_vecs : integer;
    variable fr_1, fr_2 : integer;
    variable prev_in1, prev_in2 : integer := 0;
begin
    file_open(report_file, "C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/simulation_results/tc_i024_packet_order_report.txt", write_mode);
    read_test_vectors("C:/Users/admin/OneDrive - VUT/5_zimni/NDI/project/251229_nb/AAU/AAU_NDI.srcs/sim_2/test_vectors/interface/tc_i024_packet_order.txt", 100, vectors, num_vecs);
    
    rst_sig <= '1';
    wait_clk(10);
    rst_sig <= '0';
    for i in 0 to num_vecs-1 loop
        send_frame(vectors(i).input1, fr_1, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        send_frame(vectors(i).input2, fr_2, spi_mosi, spi_miso);
        wait for c_SCLK_per*2;
        
        write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                     q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
        prev_in1 := vectors(i).input1;
        prev_in2 := vectors(i).input2;
    end loop;
    -- send final dummy frame (zeros) to flush last result
    send_frame(0, fr_1, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    send_frame(0, fr_2, spi_mosi, spi_miso);
    wait for c_SCLK_per*2;
    write_result(report_file, prev_in1, prev_in2, fr_1, fr_2, 
                 q88_add(prev_in1, prev_in2), q88_mul(prev_in1, prev_in2));
    
    file_close(report_file);
    report "TC_I024_PACKET_ORDER completed" severity note;
end procedure;

begin
    ----------------------------------------------------------------------------------
    -- instance of component
    i_dut : entity work.aau(Behavioral)
        generic map (
            data_width => data_width,
            exp_chunk_no => 16
        )    
        port map (
            clk => clk,
            rst => rst,
            CS_b => dut_mosi.cs_b,
            SCLK => dut_mosi.sclk,
            MOSI => dut_mosi.mosi,
            MISO => dut_miso.miso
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
        rst <= '1';
        wait_clk(10);
        rst <= '0';
        wait_clk(10);

        -- Automated test cases
        tc_f011_fractional(dut_mosi, dut_miso, rst);
        tc_f011_negative(dut_mosi, dut_miso, rst);
        tc_f011_boundary(dut_mosi, dut_miso, rst);
        tc_f012_rounding(dut_mosi, dut_miso, rst);
        tc_f013_overflow_add(dut_mosi, dut_miso, rst);
        tc_f013_overflow_mul(dut_mosi, dut_miso, rst);
        tc_i020_freq_1mhz(dut_mosi, dut_miso, rst);
        tc_i021_lsb_first(dut_mosi, dut_miso, rst);
        tc_i022_incomplete_frame(dut_mosi, dut_miso, rst);
        tc_i023_link_restart(dut_mosi, dut_miso, rst);
        tc_i024_packet_order(dut_mosi, dut_miso, rst);

        wait_clk(10);
        -- kill clock generator to stop simulation
        run_clk_gen <= '0';
        report "Simulation done" severity note;
        wait;
    end process;
    
    
end testbench;