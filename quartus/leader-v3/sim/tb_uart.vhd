library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;
entity tb_uart is end;
architecture test of tb_uart is
  constant period : time := 20 ns;
  constant bit_time : time := 1 sec / 9600;
  constant frame_time : time := 52080 * period;
  signal clk,rst,run,drive,tx,activity,permit,pulse,seen : std_logic := '0';
  signal complete : boolean := false;
  signal count,seen_count,starts : natural := 0;
begin
  clk<=not clk after period/2 when not complete else '0';
  dut: entity work.bt_leader_tx port map(clk,rst,run,drive,tx,activity);
  peer: entity work.bt_run_rx port map(clk,'0',tx,permit,pulse,seen);
  process(clk) begin
    if rising_edge(clk) then
      if seen='1' then seen_count<=seen_count+1; end if;
      if pulse='1' then starts<=starts+1; end if;
    end if;
  end process;
  process
    variable data : byte_t;
    variable previous : time:=0 ns;
  begin
    wait until falling_edge(tx);
    assert count<16 report "unexpected extra frame" severity failure;
    if count/=0 and count/=5 and count/=10 then
      assert now-previous=frame_time report "gap or truncated stop bit" severity failure;
    end if;
    previous:=now;
    wait for bit_time/2;
    assert tx='0' report "invalid start" severity failure;
    for k in 0 to 7 loop wait for bit_time; data(k):=tx; end loop;
    wait for bit_time;
    assert tx='1' report "invalid stop" severity failure;
    if count<5 or count=10 then assert data=x"01" severity failure;
    else assert data=x"02" severity failure; end if;
    report "frame " & integer'image(count+1) & " starts at " & time'image(previous) &
           " data " & integer'image(to_integer(unsigned(data)));
    count<=count+1;
  end process;
  process
  begin
    rst<='1'; wait for 100 us; rst<='0'; run<='1'; wait for 100 us;
    assert count=0 and tx='1' and permit='0' severity failure;
    drive<='1'; wait for 5400 us;
    assert count=5 and permit='1' and starts=1 and seen_count=5 and tx='1' severity failure;
    drive<='0'; wait for 1200 us; drive<='1'; wait for 1200 us;
    assert count=5 and permit='1' severity failure;
    drive<='0'; run<='0'; wait for 120 us; rst<='1'; wait for 5500 us;
    assert count=10 and permit='0' and tx='1' and seen_count=10 severity failure;
    report "PASS contiguous 5x01, 5x02 at 52080 clocks per frame, V8 loopback";
    rst<='0'; wait for 100 us; run<='1'; drive<='1'; wait for 150 us;
    rst<='1'; drive<='0'; run<='0'; -- abort in first byte
    wait for 7 ms;
    assert count=16 and permit='0' and tx='1' and seen_count=16 and starts=2 severity failure;
    report "PASS tb_uart: 50MHz 9600 8N1, stop replaces four pending GO bytes without a gap";
    complete<=true; wait;
  end process;
end;

