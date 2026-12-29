library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity bt_run_rx is
  generic(CLK_HZ : positive := 50000000; BAUD : positive := 9600);
  port(clk,rst,rx : in std_logic;
       run_enable,start_pulse,activity_seen : out std_logic);
end entity;

architecture rtl of bt_run_rx is
  constant N : positive := CLK_HZ/BAUD;
  type phase_t is (idle,start_bit,data_bits,stop_bit,wait_high);
  signal phase : phase_t := idle;
  signal meta,rx_sync : std_logic := '1';
  signal permit,start_i,seen_i : std_logic := '0';
  signal count : natural range 0 to N-1 := 0;
  signal idx : natural range 0 to 7 := 0;
  signal data : std_logic_vector(7 downto 0) := (others=>'0');
begin
  assert N>=8 severity failure;
  run_enable<=permit;
  start_pulse<=start_i;
  activity_seen<=seen_i;
  process(clk,rst)
  begin
    if rst='1' then
      meta<='1'; rx_sync<='1'; phase<=idle; permit<='0'; start_i<='0'; seen_i<='0';
      count<=0; idx<=0; data<=(others=>'0');
    elsif rising_edge(clk) then
      meta<=rx; rx_sync<=meta; start_i<='0'; seen_i<='0';
      if count/=0 then count<=count-1;
      else
        case phase is
          when idle =>
            if rx_sync='0' then count<=N/2-1; phase<=start_bit; end if;
          when start_bit =>
            if rx_sync='0' then idx<=0; count<=N-1; phase<=data_bits;
            else phase<=idle; end if;
          when data_bits =>
            data(idx)<=rx_sync; count<=N-1;
            if idx=7 then phase<=stop_bit; else idx<=idx+1; end if;
          when stop_bit =>
            if rx_sync='1' then
              if data=x"01" then if permit='0' then start_i<='1'; end if; permit<='1'; seen_i<='1';
              elsif data=x"02" then permit<='0'; seen_i<='1'; end if;
              phase<=idle;
            else phase<=wait_high; end if;
          when wait_high =>
            if rx_sync='1' then phase<=idle; end if;
        end case;
      end if;
    end if;
  end process;
end architecture;



