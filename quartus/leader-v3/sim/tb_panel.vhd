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
entity tb_panel is end;
architecture test of tb_panel is
  constant cycle: time:=10 ns;
  signal clk,rst_n,echo,line,trig,stby,pwm_a,pwm_b: std_logic:='0';
  signal key_n: std_logic:='1';
  signal sw: std_logic_vector(5 downto 0):="000000";
  signal addr: std_logic_vector(2 downto 0);
  signal led,seg: byte_t;
  signal sel: std_logic_vector(5 downto 0);
  signal tx,buzz:std_logic;
  signal stripe:byte_t:=x"18";
  signal quad:std_logic_vector(1 downto 0):="00";
  signal sent:natural:=0;
  signal last_byte:byte_t:=x"00";
  signal falling_count:natural:=0;
  signal completed:boolean:=false;
  signal width: natural:=0;
  type glyphs is array(0 to 9) of byte_t;
  constant font:glyphs:=(x"3F",x"06",x"5B",x"4F",x"66",x"6D",x"7D",x"07",x"7F",x"6F");
begin
  clk<=not clk after cycle/2 when not completed else '0';
  line<=stripe(to_integer(unsigned(addr))) when addr(0)/='U' else '1';
  process
    variable data:byte_t;
    constant bit_t:time:=cycle*5208;
  begin
    wait until falling_edge(tx);
    wait for bit_t/2;
    assert tx='0' severity failure;
    for i in 0 to 7 loop wait for bit_t; data(i):=tx; end loop;
    wait for bit_t;
    assert tx='1' severity failure;
    if (sent/5) mod 2=0 then assert data=x"01" severity failure;
    else assert data=x"02" severity failure; end if;
    last_byte<=data; sent<=sent+1;
    report "TX byte " & integer'image(to_integer(unsigned(data)));
  end process;
  process(buzz) begin
    if falling_edge(buzz) then falling_count<=falling_count+1; end if;
  end process;
  dut:entity work.car_top port map(clk,key_n,rst_n,sw,quad(0),quad(1),quad(1),quad(0),line,echo,'1',
      addr(2),addr(1),addr(0),trig,tx,pwm_a,open,open,pwm_b,open,open,stby,led,seg,sel,buzz);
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
    procedure press(signal key:out std_logic) is
    begin
      key<='0'; wait for 33000*cycle; key<='1'; wait for 20000*cycle;
    end;
    -- Compressed encoder stimulus, under 2047 edges per sample window.
    procedure travel(count:positive) is
    begin
      for k in 1 to count loop
        quad<=quad(0) & not quad(1);
        wait for 8*cycle;
      end loop;
      wait for 10500*cycle;
    end;
    variable initial_beeps:natural;
    type labels is array(0 to 5) of string(1 to 6);
    constant default_page: labels:=(" 00850"," 00006"," 00900"," 00450"," 00800"," 00010");
    constant plus_one: labels:=(" 00855"," 00007"," 00905"," 00455"," 00805"," 00011");
  begin
    wait for 20*cycle; rst_n<='1'; wait for 20000*cycle;
    check_page("1-----");
    for i in 0 to 5 loop
      sw<=std_logic_vector(to_unsigned(2**i,6));
      check_page(default_page(i));
      press(key_n); check_page(plus_one(i));
      press(rst_n); check_page(default_page(i));
      press(key_n); check_page(plus_one(i));
      assert stby='0' and pwm_a='0' and pwm_b='0' and tx='1' severity failure;
      report "PASS SW" & integer'image(i) & " default, increment, decrement, no repeat";
    end loop;
    sw<="000000"; wait for 25000*cycle;
    press(rst_n);
    for i in 0 to 5 loop
      sw<=std_logic_vector(to_unsigned(2**i,6));
      check_page(plus_one(i)); press(rst_n); check_page(default_page(i));
    end loop;
    sw<="000001"; check_page(" 00850"); press(rst_n); check_page(" 00850");
    sw<="000000"; wait for 25000*cycle;
    key_n<='0'; wait for 30000*cycle; key_n<='1';
    wait for 950000*cycle;
    assert stby='0' and tx='1' and sent=0 and led(7)='0' report "early launch" severity failure;
    wait for 65000*cycle;
    assert stby='1' and led(7)='1' and led(6)='0' report "local start failed" severity failure;
    sw<="001000"; check_page("100000"); -- no encoder input
    assert stby='1' severity failure;
    sw<="000000"; width<=875;
    wait until rising_edge(trig) for 70000*cycle; wait for 5000*cycle;
    check_page("100150");
    assert stby='0' report "150mm stop failed" severity failure;
    width<=1400; wait for 230000*cycle;
    assert stby='1' report "sonar release failed" severity failure;
    assert sent=5 and last_byte=x"01" severity failure;
    press(key_n); wait for 270000*cycle;
    assert stby='0' and led(6)='1' and tx='1' and sent=10 and last_byte=x"02"  severity failure;
    check_page(" 60001");
    report "PASS reset retention, local delayed start, SW3 display, near stop, release and abort";
    stripe<=x"FF"; width<=0; press(rst_n); wait for 25000*cycle;
    assert sent=10 and buzz='1' severity failure;
    initial_beeps:=falling_count;
    press(key_n); wait for 1060000*cycle;
    assert sent=11 and last_byte=x"01" and led(7)='1' and led(6)='0' and stby='1'
      report "second launch from A failed" severity failure;
    for i in 1 to 3 loop
      stripe<=x"18"; wait for 15000*cycle;
      travel(1500); stripe<=x"24"; wait for 3000*cycle;
      assert led(4)='1' and led(0)=bitval(i=3) report "branch selection" severity failure;
      stripe<=x"18"; travel(500);
      travel(8000);
      stripe<=x"24"; wait for 3000*cycle;
      stripe<=x"18"; wait for 8000*cycle;
      assert led(0)='0' severity failure;
      travel(11500); wait for 90000*cycle;
      assert led(5)='1' and led(6)='0' and sent=15 and falling_count=initial_beeps
        report "A not armed or premature stop on lap " & integer'image(i) severity failure;
      stripe<=x"FF"; wait for 65000*cycle;
      if i<3 then
        assert sent=15 and led(6)='0' and led(i)='1' and falling_count=initial_beeps
          report "premature stop or beep at A" severity failure;
        report "PASS A crossing " & integer'image(i) & " with no stop or beep";
      else
        assert sent=16 and last_byte=x"02" and led(7)='1' and led(6)='1' and stby='0'
          and pwm_a='0' and pwm_b='0' and falling_count>initial_beeps
          report "finish stop or buzzer failed" severity failure;
        check_page("3-----");
        report "PASS lap 3 A, motor stop, 02 and buzzer";
        wait for 470000*cycle; initial_beeps:=falling_count;
        wait for 30000*cycle;
        assert falling_count>initial_beeps report "buzzer too short" severity failure;
        wait for 50000*cycle; initial_beeps:=falling_count; wait for 220000*cycle;
        assert buzz='1' and falling_count=initial_beeps and sent=20 and led(7)='0'
          report "buzzer or command repeated" severity failure;
      end if;
    end loop;
    report "PASS tb_panel: 5 GO, 5 abort, 5 GO, 5 finish";
    completed<=true; wait;
  end process;
  process begin
    wait for 95 ms;
    assert completed report "panel timeout" severity failure;
    wait;
  end process;
end;
