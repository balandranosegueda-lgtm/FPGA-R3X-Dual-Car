library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity gray_scan is
  port(clk,rst,us,din: in std_logic; addr: out std_logic_vector(2 downto 0);
       bits: out byte_t; valid: out std_logic);
end;
architecture rtl of gray_scan is
  signal channel: natural range 0 to 7 := 0;
  signal timer: natural range 0 to SETTLE_US-1 := 0;
  signal buf: byte_t := (others=>'0');
begin
  addr<=std_logic_vector(to_unsigned(channel,3));
  process(clk)
    variable frame: byte_t;
  begin
    if rising_edge(clk) then
      valid<='0';
      if rst='1' then
        channel<=0; timer<=0; bits<=(others=>'0'); buf<=(others=>'0');
      elsif us='1' then
        if timer=SETTLE_US-1 then
          timer<=0; frame:=buf; frame(GRAY_MAP(channel)):=bitval(din=BLACK_LEVEL);
          buf<=frame;
          if channel=7 then channel<=0; bits<=frame; valid<='1';
          else channel<=channel+1; end if;
        else timer<=timer+1; end if;
      end if;
    end if;
  end process;
end;
