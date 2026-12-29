library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity route is
  generic(A_MARK_ONLY: boolean := false);
  port(clk,rst,run,step,marker: in std_logic; dl,dr: in count_t;
       lap: out lap_t; inner,fork_zone,branch,after_d,clear_d,guard: out std_logic;
       finish,missed: out std_logic;
       ms,clear_of_a: in std_logic := '0');
end;
architecture rtl of route is
  -- Sum of wheel counts = twice the travel of the axle centre.
  constant LIMIT: positive := 2*pulses(OUTER_MM+INNER_MM+A_LATE_MM+START_OFFSET_MM);
  signal pos: natural range 0 to LIMIT := 0;
  signal round_no: lap_t := 1;
  signal inside: boolean;
  signal length,distance_d: natural range 0 to LIMIT;
  signal start_shift: natural range 0 to LIMIT;
  signal passed: std_logic := '0';
  signal clear_ms: natural range 0 to A_CLEAR_MS := 0;
begin
  inside<=inner_at(round_no,ROLE);
  lap<=round_no; inner<=bitval(inside);
  start_shift<=2*pulses(START_OFFSET_MM) when SLAVE_CAR and round_no=1 else 0;
  length<=2*pulses(INNER_MM) when inside else 2*pulses(OUTER_MM);
  distance_d<=2*pulses(D_IN_MM) when inside else 2*pulses(D_OUT_MM);
  fork_zone<=bitval(run='1' and pos>=start_shift+2*pulses(FORK_BEGIN_MM)
             and pos<start_shift+2*pulses(FORK_END_MM));
  branch<=bitval(run='1' and pos>=start_shift+2*pulses(FORK_BEGIN_MM)
             and pos<start_shift+distance_d);
  after_d<=bitval(pos>=start_shift+distance_d);
  clear_d<=bitval(pos>=start_shift+distance_d+2*pulses(CLEAR_MM));
  guard<=bitval(pos+2*pulses(MERGE_GUARD_MM)>=start_shift+distance_d);
  process(clk)
    variable edge: natural;
    variable cross_a: boolean;
  begin
    if rising_edge(clk) then
      -- Freeze the final lap and D clearance until reset. A DONE frame must
      -- never look like a new lap 1 while the other car is still on lap 3.
      if rst='1' then
        pos<=0; round_no<=1; finish<='0'; missed<='0'; passed<='0';
        clear_ms<=0;
      elsif run='1' then
        edge:=length+start_shift;
        if A_MARK_ONLY then
          -- Arm after leaving the starting stripe and seeing ordinary track.
          -- Once armed, keep it until the next confirmed full-black mark.
          cross_a:=marker='1' and clear_ms=A_CLEAR_MS;
          if cross_a then
            clear_ms<=0;
          elsif clear_ms<A_CLEAR_MS then
            if clear_of_a='0' then clear_ms<=0;
            elsif ms='1' then clear_ms<=clear_ms+1; end if;
          end if;
        elsif ODOM_ONLY then
          if round_no=last_lap and not SLAVE_CAR then
            cross_a:=pos+2*pulses(STOP_LEAD_MM)>=edge;
          else cross_a:=pos>=edge; end if;
        else
          cross_a:=marker='1' and pos+2*pulses(A_EARLY_MM)>=edge;
        end if;
        if step='1' then pos<=clip(pos+dl+dr,0,LIMIT); end if;
        if not A_MARK_ONLY and pos>edge+2*pulses(A_LATE_MM) then missed<='1';
        elsif cross_a and passed='0' then
          if round_no=last_lap then
            passed<='1';
            if not SLAVE_CAR then finish<='1'; end if;
          else
            round_no<=round_no+1;
            if ODOM_ONLY and not A_MARK_ONLY then pos<=clip(pos-edge,0,LIMIT);
            else pos<=0; end if;
          end if;
        end if;
      end if;
    end if;
  end process;
end;
