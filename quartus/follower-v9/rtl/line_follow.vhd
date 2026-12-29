library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity line_follow is
  generic(FULL_BLACK_MARK : boolean := false);
  port(clk,rst,ms,valid: in std_logic; bits: in byte_t;
       fork_zone,inner: in std_logic; steer: out speed_t;
       marker,lost,visible: out std_logic;
       gap_ms: out natural range 0 to LOST_MS; watch_enable: in std_logic := '1');
end;
architecture rtl of line_follow is
  -- Constant ROM: centroid for normal tracking, first/last cluster for a fork.
  subtype error_t is integer range -7 to 7;
  type item_t is record
    center,leftmost,rightmost: error_t;
    wide: std_logic;
  end record;
  type table_t is array(0 to 255) of item_t;
  function make_table return table_t is
    variable t: table_t;
    variable m: unsigned(7 downto 0);
    variable n,s,first,last,edge,l,r: integer;
  begin
    for k in 0 to 255 loop
      m:=to_unsigned(k,8); n:=0; s:=0; first:=-1; last:=0; edge:=-1; l:=0; r:=0;
      for i in 0 to 7 loop
        if m(i)='1' then
          if first=-1 then first:=i; end if;
          if edge=-1 then edge:=i; end if;
          n:=n+1; s:=s+2*i-7; last:=i;
          if edge=first then l:=first+i-7; end if;
          r:=edge+last-7;
        else edge:=-1; end if;
      end loop;
      t(k):=(0,l,r,bitval(n>=MARK_WIDTH));
      if n>0 then t(k).center:=s/n; end if;
    end loop;
    return t;
  end;
  constant lut: table_t := make_table;
  signal unseen: natural range 0 to LOST_MS := LOST_MS;
  signal wide_run: natural range 0 to MARK_FRAMES := 0;
  signal held: error_t := 0;
begin
  gap_ms<=unseen;
  lost<=bitval(unseen=LOST_MS);
  visible<=bitval(bits/=x"00");
  steer<=clip(held*TURN_GAIN,-WHEEL_MAX,WHEEL_MAX);
  process(clk)
    variable e: item_t;
  begin
    if rising_edge(clk) then
      marker<='0';
      if rst='1' then unseen<=LOST_MS; wide_run<=0; held<=0;
      else
        -- Count only ticks with an empty scan. A normal interval between
        -- two good frames must not show up as a 1 ms dropout on the panel.
        if ms='1' and watch_enable='1' and bits=x"00" and unseen<LOST_MS then unseen<=unseen+1; end if;
        if valid='1' then
          e:=lut(to_integer(unsigned(bits)));
          if bits/=x"00" then unseen<=0; end if;
          if (FULL_BLACK_MARK and bits=x"FF") or
             (not FULL_BLACK_MARK and e.wide='1') then
            if wide_run<MARK_FRAMES then
              if wide_run=MARK_FRAMES-1 then marker<='1'; end if;
              wide_run<=wide_run+1;
            end if;
          else
            wide_run<=0;
          end if;
          if bits/=x"00" and e.wide='0' then
            if fork_zone='0' then held<=e.center;
            elsif inner='1' then held<=e.leftmost;
            else held<=e.rightmost; end if;
          end if;
        end if;
      end if;
    end if;
  end process;
end;

