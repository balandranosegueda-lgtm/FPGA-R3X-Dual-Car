library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;
entity tb_panel_bounds is end;
architecture test of tb_panel_bounds is
  signal clk,echo,trig,good,fresh,bad: std_logic:='0';
  signal rst,show: std_logic:='1';
  signal dash: std_logic:='0';
  signal lap:lap_t:=2;
  signal status:echo_status_t;
  signal distance:range_t;
  signal seg:byte_t;
  signal sel:std_logic_vector(5 downto 0);
  signal value:unsigned(15 downto 0):=to_unsigned(450,16);
  type row is array(5 downto 0) of byte_t;
  signal panel_ok:boolean:=false;
begin
  clk<=not clk after 5 ns;
  panel:entity work.dashboard port map(clk,rst,'1','0',value,'0',seg,sel,open,lap,show,dash);
  sonar:entity work.sr04_core port map(clk,rst,'1',echo,trig,distance,good,fresh,bad,status);
  process
    procedure check(expected:row) is
      variable mask:std_logic_vector(5 downto 0);
    begin
      wait for 110 us;
      for i in 0 to 5 loop
        mask:=(others=>'1'); mask(i):='0';
        wait until sel=mask for 60 us;
        assert sel=mask and seg=expected(i) severity failure;
      end loop;
    end;
  begin
    wait until rst='0';
    check((x"5B",x"3F",x"3F",x"66",x"6D",x"3F")); -- 200450
    lap<=3; value<=to_unsigned(8191,16);
    check((x"4F",x"3F",x"7F",x"06",x"6F",x"06")); -- 308191
    dash<='1'; check((x"4F",x"40",x"40",x"40",x"40",x"40"));
    dash<='0'; show<='0'; value<=to_unsigned(65535,16);
    check((x"00",x"7D",x"6D",x"6D",x"4F",x"6D")); -- blank + 65535
    panel_ok<=true; wait;
  end process;
  process
  begin
    wait for 30 ns; rst<='0';
    wait until fresh='1'; assert status=ECHO_MISSING and good='0' severity failure;
    wait until falling_edge(trig); wait for 1 us; echo<='1';
    wait until fresh='1'; assert status=ECHO_INVALID and good='0' severity failure;
    wait until fresh='1'; wait for 1 ns;
    assert status=ECHO_INVALID and good='0' and bad='1' and trig='0' severity failure;
    echo<='0'; wait until falling_edge(trig); wait for 1 us;
    echo<='1'; wait for 26260 ns; echo<='0';
    wait until fresh='1'; wait for 1 ns;
    assert status=ECHO_VALID and good='1' and bad='0' and distance=450 severity failure;
    assert panel_ok severity failure;
    report "PASS tb_panel_bounds" severity note; wait;
  end process;
end;
