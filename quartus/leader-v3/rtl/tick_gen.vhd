library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity tick_gen is
  port(clk,rst: in std_logic; us,ms,sample: out std_logic);
end;
architecture rtl of tick_gen is
  constant DIVISOR : positive := CLK_HZ/1000000;
  signal a: natural range 0 to DIVISOR-1 := 0;
  signal b: natural range 0 to 999 := 0;
  signal c: natural range 0 to WINDOW_MS-1 := 0;
begin
  assert CLK_HZ mod 1000000=0 severity failure;
  process(clk) begin
    if rising_edge(clk) then
      us<='0'; ms<='0'; sample<='0';
      if rst='1' then a<=0; b<=0; c<=0;
      elsif a=DIVISOR-1 then
        us<='1'; a<=0;
        if b=999 then
          ms<='1'; b<=0;
          if c=WINDOW_MS-1 then sample<='1'; c<=0;
          else c<=c+1; end if;
        else b<=b+1; end if;
      else a<=a+1; end if;
    end if;
  end process;
end;
