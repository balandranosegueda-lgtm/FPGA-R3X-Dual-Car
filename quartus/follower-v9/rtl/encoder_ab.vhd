library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity encoder_ab is
  generic(INVERT: boolean := false);
  port(clk,rst,sample,a,b: in std_logic; delta: out count_t;
       total: out unsigned(15 downto 0); illegal: out std_logic);
end;
architecture rtl of encoder_ab is
  signal prev: std_logic_vector(1 downto 0) := "00";
  signal acc: count_t := 0;
  signal pos: unsigned(15 downto 0) := (others=>'0');
begin
  total<=pos;
  process(clk)
    variable code: std_logic_vector(3 downto 0);
    variable d: integer range -1 to 1;
  begin
    if rising_edge(clk) then
      code:=prev & a & b; prev<=a & b; d:=0;
      if rst='1' then
        pos<=(others=>'0'); acc<=0; delta<=0; illegal<='0';
      else
        case code is
          when "0001"|"0111"|"1110"|"1000" => d:=1;
          when "0010"|"1011"|"1101"|"0100" => d:=-1;
          when "0011"|"1100"|"0110"|"1001" => illegal<='1';
          when others => null;
        end case;
        if INVERT then d:=-d; end if;
        if d=1 then pos<=pos+1; elsif d=-1 then pos<=pos-1; end if;
        -- An edge on the boundary belongs to the new window.
        if sample='1' then delta<=acc; acc<=d;
        else acc<=clip(acc+d,count_t'low,count_t'high); end if;
      end if;
    end if;
  end process;
end;
