-- Simulation only. One simulated clock per microsecond instead of 50.
-- Keep all tick ratios and real VHDL controller constants intact.
library ieee;
use ieee.std_logic_1164.all;
use work.config.all;
architecture fast of tick_gen is
  signal t: natural range 0 to WINDOW_MS*1000-1:=0;
begin
  us<=not rst;
  ms<=bitval(t mod 1000=999);
  sample<=bitval(t=WINDOW_MS*1000-1);
  process(clk) begin
    if rising_edge(clk) then
      if rst='1' or t=WINDOW_MS*1000-1 then t<=0; else t<=t+1; end if;
    end if;
  end process;
end;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;
entity tb_panel_car is end;
architecture test of tb_panel_car is
  constant cycle: time:=10 ns;
  signal clk,rst_n,echo,line,trig,stby,pwm_a,pwm_b: std_logic:='0';
  signal key_n: std_logic:='1';
  signal sw: std_logic_vector(5 downto 0):="000000";
  signal addr: std_logic_vector(2 downto 0);
  signal led,seg: byte_t;
  signal sel: std_logic_vector(5 downto 0);
  signal width: natural:=0;
  type glyphs is array(0 to 9) of byte_t;
  constant font:glyphs:=(x"3F",x"06",x"5B",x"4F",x"66",x"6D",x"7D",x"07",x"7F",x"6F");
begin
  clk<=not clk after cycle/2;
  line<='1' when addr="011" or addr="100" else '0';
  dut:entity work.car_top port map(clk,key_n,rst_n,sw,'0','0','0','0',line,echo,'1',
      addr(2),addr(1),addr(0),trig,open,pwm_a,open,open,pwm_b,open,open,stby,led,seg,sel,open);
  process
    variable t:time;
    variable w:natural;
  begin
    wait until rising_edge(trig); t:=now; w:=width;
    wait until falling_edge(trig);
    assert now-t=TRIG_US*cycle severity failure;
    if w>0 then wait for 200*cycle; echo<='1'; wait for w*cycle; echo<='0'; end if;
  end process;
  process
    procedure check_page(expected:string) is
      variable mask:std_logic_vector(5 downto 0);
      variable ch:character;
      variable pat:byte_t;
    begin
      wait for 11*1000*cycle;
      for i in 0 to 5 loop
        mask:=(others=>'1'); mask(i):='0';
        wait until sel=mask for 6000*cycle;
        assert sel=mask report "missing digit " & integer'image(i) severity failure;
        ch:=expected(6-i);
        if ch='-' then pat:=x"40";
        elsif ch=' ' then pat:=x"00";
        else pat:=font(character'pos(ch)-character'pos('0')); end if;
        assert seg=pat report expected & " digit " & integer'image(i) &
          " actual segment bits " & integer'image(to_integer(unsigned(seg))) severity failure;
      end loop;
    end;
    procedure pings(n:positive; w:natural) is
    begin
      width<=w;
      for i in 1 to n loop wait until rising_edge(trig); end loop;
      wait for (w+3500)*cycle;
    end;
  begin
    wait for 20*cycle; rst_n<='1';
    check_page("1-----");
    pings(1,2626); check_page("100450");
    sw<="001100"; check_page("100000");
    sw<="000001"; check_page(" 00780");
    rst_n<='0'; wait for 45000*cycle; check_page(" 00775");
    rst_n<='1'; wait for 20000*cycle;
    key_n<='0'; wait for 50000*cycle; check_page(" 00780");
    assert stby='0' and pwm_a='0' and pwm_b='0' severity failure;
    key_n<='1'; wait for 20000*cycle;
    key_n<='0'; wait for 20000*cycle; check_page(" 00785");
    sw<="000000"; wait for 30000*cycle; key_n<='1'; wait for 25000*cycle;
    rst_n<='0'; wait for 25000*cycle; rst_n<='1'; wait for 25000*cycle;
    sw<="000001"; check_page(" 00785");
    sw<="000111"; check_page(" 50024");
    report "PASS SW0 speed keys, no repeat, reset retention and gray page" severity note;
    sw<="0010"; check_page(" 00003");
    key_n<='0'; wait for 40000*cycle; check_page(" 00004");
    key_n<='1'; wait for 21000*cycle;
    sw<="0100"; check_page(" 00750");
    key_n<='0'; wait for 40000*cycle; check_page(" 00755");
    key_n<='1'; wait for 21000*cycle;
    sw<="1000"; check_page(" 00600");
    rst_n<='0'; wait for 40000*cycle; check_page(" 00595");
    rst_n<='1'; wait for 21000*cycle;
    sw<="0010"; check_page(" 00004");
    sw<="0100"; check_page(" 00755");
    sw<="0001"; check_page(" 00730");
    assert stby='0' and pwm_a='0' and pwm_b='0' severity failure;
    sw<="0011"; check_page(" 51000");
    sw<="0101"; check_page(" 52000");
    sw<="1011"; check_page(" 00000");
    report "PASS one switch per setting and independent diagnostics" severity note;
    sw<="0000"; pings(1,0); check_page("1-----");
    pings(4,38000); check_page("1-----");
    key_n<='0'; wait for 25000*cycle; key_n<='1';
    wait for 1050000*cycle;
    assert stby='1' and led(7)='0' report "open track startup failed" severity failure;
    pings(1,1050); check_page("100180");
    assert stby='1' severity failure;
    pings(1,875); check_page("100150");
    assert stby='0' and led(7)='0' report "failed to stop at 150 mm" severity failure;
    wait for 550000*cycle;
    assert stby='0' and pwm_a='0' and pwm_b='0' and led(7)='0' severity failure;
    check_page("100150");
    pings(2,1050); check_page("100180");
    assert stby='0' and led(7)='0' severity failure;
    pings(2,0); check_page("1-----");
    assert stby='0' and led(7)='0' severity failure;
    pings(2,38000); check_page("1-----");
    assert stby='1' and led(7)='0' report "open path did not resume" severity failure;
    pings(1,700); assert stby='0' severity failure;
    pings(2,3501); assert stby='0' severity failure;
    pings(1,3501); check_page("100600");
    assert stby='1' and led(7)='0' report "did not resume drive" severity failure;
    sw<="1000"; check_page("100000");
    assert stby='1' severity failure;
    sw<="0000"; pings(1,49); check_page("1-----");
    pings(2,49); check_page(" 60004");
    assert led(6)='1' and led(7)='0' and stby='0' severity failure;
    sw<="1100"; check_page(" 60004");
    sw<="0111"; check_page(" 50024");
    sw<="0100"; check_page(" 60004");
    sw<="0011"; check_page(" 51000");
    sw<="0101"; check_page(" 52000");
    sw<="1011"; check_page(" 00000");
    sw<="1000";
    rst_n<='0'; wait for 45000*cycle; check_page(" 00595");
    rst_n<='1'; wait for 25000*cycle;
    sw<="0001"; check_page(" 00730");
    report "PASS post-fault diagnostic pages and edit retention" severity note;
    report "PASS tb_panel_car" severity note; wait;
  end process;
end;
