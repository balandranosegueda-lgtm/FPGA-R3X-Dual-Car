library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity inputs is
  port(clk,ms,key_n: in std_logic;
       raw: in std_logic_vector(13 downto 0);
       clean: out std_logic_vector(13 downto 0);
       press: out std_logic);
end;
architecture rtl of inputs is
  signal meta,syn: std_logic_vector(14 downto 0) := (others=>'1');
  signal stable: std_logic := '0'; -- need a released key after power up
  signal age: natural range 0 to KEY_MS-1 := 0;
begin
  clean<=syn(raw'range);
  process(clk) begin
    if rising_edge(clk) then
      meta<=key_n & raw; syn<=meta; press<='0';
      if ms='1' then
        if syn(syn'high)=stable then age<=0;
        elsif age=KEY_MS-1 then
          stable<=syn(syn'high); age<=0; press<=not syn(syn'high);
        else age<=age+1; end if;
      end if;
    end if;
  end process;
end;
