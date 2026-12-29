library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity solo_course is
  port(clk,rst,run,ms,step,valid,mark_a : in std_logic;
       bits : in byte_t;
       mode_b,single_lap : in std_logic;
       dl,dr : in count_t;
       normal_steer : in speed_t;
       lap : out lap_t;
       inner_section,b_locked,a_armed,finish : out std_logic;
       fault : out fault_t;
       steer,speed_cap : out speed_t;
       lap_count,b_count,d_count,a_count : out natural range 0 to COURSE_COUNT_LIMIT;
       road_limit : out road_speed_t;
       open_speed : in open_speed_t := OPEN_SPEED_DEFAULT;
       pass_limit : in road_speed_t := PASS_DEFAULT;
       yield_limit : in road_speed_t := YIELD_DEFAULT;
       first_a_exit,obstacle_enable : out std_logic);
end;

architecture rtl of solo_course is
  type phase_t is (SEEK_START_A, WAIT_B, SELECT_B, LOCK_B, RUN_BRANCH, MERGE_D,
                   RETURN_A, FINISHED, FAILED);
  subtype lane_error_t is integer range -7 to 7;
  type region_t is record
    center : lane_error_t;
    width : natural range 0 to 8;
  end record;
  type regions_t is array(0 to 3) of region_t;
  type scan_t is record
    num : natural range 0 to 4;
    regions : regions_t;
  end record;
  type scan_table_t is array(0 to 255) of scan_t;
  function make_scans return scan_table_t is
    variable result : scan_table_t;
    variable mask : unsigned(7 downto 0);
    variable first : integer range -1 to 7;
    variable count : natural range 0 to 4;
  begin
    for k in result'range loop
      mask:=to_unsigned(k,8);
      first:=-1;
      count:=0;
      result(k).regions:=(others=>(center=>0,width=>0));
      for i in 0 to 8 loop
        if i=8 then
          if first>=0 then
            result(k).regions(count):=(first+i-1-7,i-first);
            count:=count+1;
          end if;
        elsif mask(i)='1' then
          if first<0 then first:=i; end if;
        elsif first>=0 then
          result(k).regions(count):=(first+i-1-7,i-first);
          count:=count+1;
          first:=-1;
        end if;
      end loop;
      result(k).num:=count;
    end loop;
    return result;
  end;
  constant SCANS : scan_table_t := make_scans;

  -- Position uses the sum of both wheels. Comparing with doubled thresholds
  -- preserves half counts without changing the speed-loop calibration.
  subtype position_t is natural range 0 to 2*COURSE_COUNT_LIMIT;
  signal pos,b_pos : position_t := 0;
  signal phase : phase_t := WAIT_B;
  signal started : std_logic := '0';
  signal on_confirmed_a : std_logic := '0';
  signal plan : plan_t := SOLO_MODE_A;
  signal final_lap,round_no : lap_t := 1;
  signal target_inner : std_logic;
  signal route_error,last_branch_error : lane_error_t := 0;
  signal override_line,section : std_logic := '0';
  signal split_frames,join_frames : natural range 0 to B_CONFIRM_FRAMES := 0;
  signal branch_clear : natural range 0 to B_CLEAR_FRAMES := 0;
  signal merge_frames : natural range 0 to D_CONFIRM_FRAMES := 0;
  signal merge_clear : natural range 0 to D_CLEAR_FRAMES := 0;
  signal quiet_ms : natural range 0 to A_CLEAR_MS := 0;
  signal d_open,d_close : natural range 0 to COURSE_COUNT_LIMIT;
  signal a_open,a_slow : natural range 0 to COURSE_COUNT_LIMIT;
  signal reached_d_window,d_window_expired,accept_a : std_logic;
  signal cap,requested_speed : speed_t := CRUISE;
  signal section_limit : road_speed_t := CRUISE;
  signal pass_lap,yield_lap : boolean;
  signal scan : scan_t;
begin
  assert START_A_SEARCH_COUNTS<COURSE_COUNT_LIMIT severity failure;
  assert B_OPEN_COUNTS<B_CLOSE_COUNTS and B_EXIT_COUNTS<B_LOCK_MAX_COUNTS
    and B_CLOSE_COUNTS+B_LOCK_MAX_COUNTS<COURSE_COUNT_LIMIT severity failure;
  assert B_JOIN_WIDTH<=8 and B_SPLIT_WIDTH<=4 and B_BIAS_ERROR<=7
    and B_CENTER_ERROR<=7 and B_TRACK_JUMP<=14 severity failure;
  assert D_IN_OPEN_FROM_B<D_IN_CLOSE_FROM_B and D_OUT_OPEN_FROM_B<D_OUT_CLOSE_FROM_B
    and B_CLOSE_COUNTS+D_IN_CLOSE_FROM_B<A_IN_OPEN_COUNTS
    and B_CLOSE_COUNTS+D_OUT_CLOSE_FROM_B<A_OUT_OPEN_COUNTS
    and A_IN_OPEN_COUNTS<=A_IN_SLOW_COUNTS and A_OUT_OPEN_COUNTS<=A_OUT_SLOW_COUNTS
    and A_IN_SLOW_COUNTS<COURSE_COUNT_LIMIT and A_OUT_SLOW_COUNTS<COURSE_COUNT_LIMIT
    severity failure;
  assert B_SPEED<=CRUISE and A_FINISH_SPEED<=CRUISE severity failure;

  scan<=SCANS(to_integer(unsigned(bits)));
  target_inner<=plan(round_no);
  d_open<=D_IN_OPEN_FROM_B when target_inner='1' else D_OUT_OPEN_FROM_B;
  d_close<=D_IN_CLOSE_FROM_B when target_inner='1' else D_OUT_CLOSE_FROM_B;
  a_open<=A_IN_OPEN_COUNTS when target_inner='1' else A_OUT_OPEN_COUNTS;
  a_slow<=A_IN_SLOW_COUNTS when target_inner='1' else A_OUT_SLOW_COUNTS;
  reached_d_window<=bitval(pos>=b_pos+2*d_open);
  d_window_expired<=bitval(pos>=b_pos+2*d_close);
  accept_a<=bitval(phase=RETURN_A and quiet_ms=A_CLEAR_MS and pos>=2*a_open);

  lap<=round_no;
  first_a_exit<=bitval(BT_FOLLOWER_CONTROL and FOLLOW_SYNC_START_A and
                        started='1' and round_no=1 and phase=WAIT_B);
  -- The scheduled rear position spans lap 2 exit D to lap 3 exit B.
  -- Raw stop and sonar faults stay active even with gap feedback disabled.
  obstacle_enable<=bitval((round_no=2 and phase=RETURN_A) or
                          (round_no=3 and (phase=WAIT_B or phase=SELECT_B or phase=LOCK_B)));
  pass_lap<=round_no=3 and target_inner='1';
  yield_lap<=round_no=2 and target_inner='0';
  lap_count<=pos/2;
  inner_section<=section and run;
  b_locked<=bitval(phase=LOCK_B or phase=RUN_BRANCH or phase=MERGE_D or phase=RETURN_A);
  a_armed<=accept_a;
  steer<=clip(route_error*TURN_GAIN,-WHEEL_MAX,WHEEL_MAX)
         when override_line='1' else normal_steer;
  -- Keep SELECT_B and LOCK_B intact. Both limiters see the same ceiling
  -- during the branch, even if the pass setting exceeds normal cruise.
  section_limit<=pass_limit when pass_lap and
                                 (phase=RUN_BRANCH or phase=MERGE_D) else
                 yield_limit when yield_lap and
                                  (phase=RUN_BRANCH or phase=MERGE_D) else open_speed;
  road_limit<=section_limit;
  requested_speed<=YIELD_B_SPEED when yield_lap
                                      and (phase=SELECT_B or phase=LOCK_B) else
                   PASS_B_APPROACH_SPEED when phase=SELECT_B and pass_lap else
                   PASS_B_LOCK_SPEED when phase=LOCK_B and pass_lap else
                   B_SPEED when phase=SELECT_B or phase=LOCK_B else
                   A_FINISH_SPEED when phase=RETURN_A and round_no=final_lap
                     and (pos>=2*a_slow or bits=x"FF") else section_limit;
  speed_cap<=cap;

  process(clk)
  begin
    if rising_edge(clk) then
      if rst='1' or (run='0' and (started='0' or not BT_FOLLOWER_CONTROL)) then cap<=open_speed;
      elsif run='1' and ms='1' then
        cap<=clip(requested_speed,cap-COURSE_RAMP_MM_S_PER_MS,
                                   cap+COURSE_RAMP_MM_S_PER_MS);
      end if;
    end if;
  end process;

  -- The one-cycle marker can precede a manual or Bluetooth start.
  -- Remember it only while the sensor is still over the same stripe.
  process(clk)
  begin
    if rising_edge(clk) then
      if rst='1' or bits/=x"FF" then on_confirmed_a<='0';
      elsif mark_a='1' then on_confirmed_a<='1'; end if;
    end if;
  end process;

  process(clk)
    variable split : boolean;
    variable outermost,nearest : lane_error_t;
    variable center_delta,bias : integer;
  begin
    if rising_edge(clk) then
      if rst='1' then
        phase<=WAIT_B; started<='0'; plan<=SOLO_MODE_A;
        round_no<=1; final_lap<=1; pos<=0; b_pos<=0;
        split_frames<=0; join_frames<=0; branch_clear<=0;
        merge_frames<=0; merge_clear<=0; quiet_ms<=0;
        route_error<=0; last_branch_error<=0; override_line<='0'; section<='0';
        fault<=OK; finish<='0'; b_count<=0; d_count<=0; a_count<=0;
      elsif run='1' and started='0' then
        started<='1';
        if BT_FOLLOWER_CONTROL and FOLLOW_SYNC_START_A then
          if on_confirmed_a='0' or bits/=x"FF" then phase<=SEEK_START_A;
          end if;
        end if;
        if mode_b='1' then plan<=SOLO_MODE_B; else plan<=SOLO_MODE_A; end if;
        if single_lap='1' then final_lap<=1; else final_lap<=3; end if;
      elsif run='1' and phase/=FINISHED and phase/=FAILED then
        if step='1' then pos<=clip(pos+dl+dr,0,position_t'high); end if;

        if quiet_ms<A_CLEAR_MS then
          if bits=x"00" or bits=x"FF" then quiet_ms<=0;
          elsif ms='1' then quiet_ms<=quiet_ms+1; end if;
        end if;

        if accept_a='1' and mark_a='1' then
          a_count<=pos/2;
          quiet_ms<=0;
          if round_no=final_lap then
            phase<=FINISHED; finish<='1';
          else
            round_no<=round_no+1; phase<=WAIT_B; pos<=0;
            split_frames<=0; join_frames<=0; branch_clear<=0;
            merge_frames<=0; merge_clear<=0; override_line<='0';
            last_branch_error<=0;
          end if;
        else
          case phase is
            when SEEK_START_A =>
              -- First crossing sets zero only. Subsequent laps use RETURN_A.
              if mark_a='1' or (on_confirmed_a='1' and bits=x"FF") then
                a_count<=pos/2; pos<=0; quiet_ms<=0; phase<=WAIT_B;
              elsif pos>2*START_A_SEARCH_COUNTS then
                fault<=NO_MARK; phase<=FAILED;
              end if;
            when WAIT_B =>
              if pos>=2*B_OPEN_COUNTS then phase<=SELECT_B; end if;
            when SELECT_B =>
              if pos>2*B_CLOSE_COUNTS then
                fault<=FORK_NOT_FOUND; phase<=FAILED;
              -- On an all-white scan, keep the last branch bias and the
              -- accumulated fork confirmation. The line follower also holds
              -- its last steering value during this short sensor gap.
              elsif valid='1' and bits/=x"00" then
                split:=scan.num=2 and scan.regions(0).width>=B_SPLIT_WIDTH
                                  and scan.regions(1).width>=B_SPLIT_WIDTH;
                if target_inner='1' then
                  outermost:=scan.regions(0).center; bias:=-B_BIAS_ERROR;
                else
                  outermost:=scan.regions(1).center; bias:=B_BIAS_ERROR;
                end if;
                if split then
                  -- Select by physical side from the first two-region scan.
                  -- Repeated sightings are required before committing.
                  join_frames<=0;
                  if split_frames=0 or abs(outermost-last_branch_error)<=B_TRACK_JUMP then
                    route_error<=outermost; override_line<='1'; last_branch_error<=outermost;
                    if split_frames=B_CONFIRM_FRAMES-1 then
                      b_pos<=pos; b_count<=pos/2; phase<=LOCK_B; section<=target_inner;
                    else split_frames<=split_frames+1; end if;
                  else split_frames<=0;
                  end if;
                else
                  split_frames<=0;
                  if scan.num=1 and bits/=x"FF" and scan.regions(0).width>=B_JOIN_WIDTH then
                    if join_frames<B_CONFIRM_FRAMES then join_frames<=join_frames+1; end if;
                    if join_frames>=B_CONFIRM_FRAMES-1 then
                      route_error<=clip(scan.regions(0).center+bias,-7,7);
                      override_line<='1';
                    end if;
                  elsif scan.num=1 and bits/=x"FF" then
                    join_frames<=0; override_line<='0';
                  else
                    join_frames<=0;
                  end if;
                end if;
              end if;
            when LOCK_B =>
              if pos>b_pos+2*B_LOCK_MAX_COUNTS then
                fault<=BRANCH_NOT_CLEAR; phase<=FAILED;
              -- Do not erase the locked branch or its clear-frame progress
              -- for one all-white scan at the fork.
              elsif valid='1' and bits/=x"00" then
                -- Never change side while both regions are visible.
                -- Ignore a lone region that jumps away from the locked line.
                outermost:=scan.regions(0).center;
                if scan.num=2 and target_inner='0' then outermost:=scan.regions(1).center; end if;
                center_delta:=abs(outermost-last_branch_error);
                if ((scan.num=1 and bits/=x"FF") or scan.num=2)
                   and center_delta<=B_TRACK_JUMP then
                  route_error<=outermost; last_branch_error<=outermost;
                end if;
                if scan.num=1 and bits/=x"FF" and center_delta<=B_TRACK_JUMP
                   and abs(outermost)<=B_CENTER_ERROR then
                  if branch_clear<B_CLEAR_FRAMES then branch_clear<=branch_clear+1; end if;
                  if branch_clear>=B_CLEAR_FRAMES-1 and pos>=b_pos+2*B_EXIT_COUNTS then
                    override_line<='0'; phase<=RUN_BRANCH;
                  end if;
                else branch_clear<=0;
                end if;
              end if;
            when RUN_BRANCH =>
              if d_window_expired='1' then
                d_count<=pos/2; section<='0'; phase<=RETURN_A;
                override_line<='0';
              elsif valid='1' then
                if scan.num=1 and bits/=x"FF" then
                  last_branch_error<=scan.regions(0).center;
                end if;
                if reached_d_window='1' and scan.num=2 then
                  if merge_frames=D_CONFIRM_FRAMES-1 then
                    phase<=MERGE_D;
                  else merge_frames<=merge_frames+1; end if;
                  -- Stay on the region continuous with the incoming line.
                  nearest:=scan.regions(0).center;
                  if abs(scan.regions(1).center-last_branch_error)<abs(nearest-last_branch_error) then
                    nearest:=scan.regions(1).center;
                  end if;
                  route_error<=nearest; last_branch_error<=nearest; override_line<='1';
                elsif scan.num=1 and bits/=x"FF" then
                  merge_frames<=0; override_line<='0';
                else merge_frames<=0;
                end if;
              end if;
            when MERGE_D =>
              if d_window_expired='1' then
                d_count<=pos/2; section<='0'; phase<=RETURN_A;
                override_line<='0';
              elsif valid='1' then
                if scan.num=2 then
                  nearest:=scan.regions(0).center;
                  if abs(scan.regions(1).center-last_branch_error)<abs(nearest-last_branch_error) then
                    nearest:=scan.regions(1).center;
                  end if;
                  route_error<=nearest; last_branch_error<=nearest;
                  merge_clear<=0;
                elsif scan.num=1 and bits/=x"FF"
                      and abs(scan.regions(0).center-last_branch_error)<=B_TRACK_JUMP then
                  route_error<=scan.regions(0).center; last_branch_error<=scan.regions(0).center;
                  if merge_clear=D_CLEAR_FRAMES-1 then
                    d_count<=pos/2; section<='0'; phase<=RETURN_A;
                    override_line<='0';
                  else merge_clear<=merge_clear+1; end if;
                else merge_clear<=0;
                end if;
              end if;
            when others => null;
          end case;
        end if;
      end if;
    end if;
  end process;
end;

