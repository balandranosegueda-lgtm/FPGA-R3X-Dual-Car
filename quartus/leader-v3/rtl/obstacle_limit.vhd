library ieee;
use ieee.std_logic_1164.all;
use work.config.all;

-- Longitudinal limiter. The top level still applies the original course cap.
entity obstacle_limit is
  port(clk,rst,ms,run,fresh: in std_logic; status: in echo_status_t;
       mm: in range_t; cruise_cmd: out speed_t;
       obstacle_wait,ranging_fault,display_good: out std_logic;
       display_mm: out range_t; open_speed: in road_speed_t := CRUISE;
       follow_accel: in follow_accel_t := OBST_ACCEL_PER_MS;
       follow_limit: in follow_speed_t := FOLLOW_SPEED_DEFAULT;
       trend_gain: in trend_gain_t := FOLLOW_TREND_GAIN;
       first_a_exit,obstacle_enable: in std_logic := '1');
end;
architecture rtl of obstacle_limit is
  signal age: natural range 0 to OBST_STALE_MS := 0;
  signal invalid_count: natural range 0 to BAD_PINGS := 0;
  signal clears,misses: natural range 0 to OBST_RESUME_FRAMES := 0;
  signal last_raw,distance,previous: range_t := 0;
  signal valid,held,failed,have_previous,started: std_logic := '0';
  signal cap,goal: natural range 0 to BRANCH_SPEED_MAX := 0;
  signal follow_max : natural range 0 to follow_speed_t'high := FOLLOW_SPEED_DEFAULT;
  signal sample_valid,apply_step: std_logic := '0';
  signal correction: integer range -FOLLOW_STEP_DOWN to follow_accel_t'high*PING_MS := 0;
begin
  assert START_A_DIP_MM+OBST_STOP_MM<FOLLOW_TARGET_MM severity failure;
  assert OBST_STOP_MM<OBST_RESUME_MM and OBST_RESUME_MM<=FOLLOW_TARGET_MM
    and OBST_MIN_SPEED<=FOLLOW_START_SPEED and FOLLOW_START_SPEED<=CRUISE
    and OBST_STALE_MS>PING_MS+(ECHO_WAIT_US+ECHO_STUCK_US)/1000 severity failure;
  failed<=bitval(age=OBST_STALE_MS or invalid_count=BAD_PINGS);
  ranging_fault<=failed;
  obstacle_wait<=held or bitval(run='1' and goal=0 and obstacle_enable='1');
  display_good<=valid and not failed;
  display_mm<=distance;
  follow_max<=clip(open_speed,0,follow_limit);
  cruise_cmd<=open_speed when run='1' and obstacle_enable='0' and held='0' and failed='0' else
              cap when run='1' and held='0' and failed='0' and goal>0 else 0;

  -- Keep measuring while stopped. Shorter returns pass immediately.
  -- Count missing echoes separately so one dropout cannot restore cruise.
  process(clk)
  begin
    if rising_edge(clk) then
      sample_valid<='0';
      if rst='1' then
        age<=0; invalid_count<=0; clears<=0; misses<=0;
        last_raw<=0; distance<=0; valid<='0'; held<='0';
      elsif fresh='1' then
        age<=0;
        if status=ECHO_VALID and mm>0 then
          sample_valid<='1'; valid<='1'; invalid_count<=0; misses<=0;
          if valid='1' and mm>last_raw+FOLLOW_JUMP_MM then
            distance<=last_raw;
          else distance<=mm; end if;
          last_raw<=mm;
          if mm<=OBST_STOP_MM then held<='1'; end if;
          if mm<OBST_RESUME_MM then clears<=0;
          elsif clears=OBST_RESUME_FRAMES-1 then held<='0'; clears<=0;
          else clears<=clears+1; end if;
        elsif status=ECHO_BEYOND or status=ECHO_MISSING then
          valid<='0'; invalid_count<=0; clears<=0;
          if misses<OBST_RESUME_FRAMES then misses<=misses+1; end if;
          if misses>=OBST_RESUME_FRAMES-1 then held<='0'; end if;
        else
          valid<='0'; clears<=0; misses<=0;
          if distance>0 and distance<=FOLLOW_TARGET_MM then held<='1'; end if;
          if invalid_count<BAD_PINGS then invalid_count<=invalid_count+1; end if;
        end if;
      elsif ms='1' and age<OBST_STALE_MS then
        age<=age+1;
        if age=OBST_STALE_MS-1 then valid<='0'; clears<=0; misses<=0; end if;
      end if;
    end if;
  end process;

  -- One correction per filtered sample. Trend changes the magnitude only.
  -- Suppress the difference term across interruptions and missing data.
  process(clk)
    variable e,change: integer range -8191 to 8191;
    variable adjustment: integer;
  begin
    if rising_edge(clk) then
      apply_step<='0';
      if rst='1' or run='0' or obstacle_enable='0' or held='1' or failed='1' or valid='0' then
        have_previous<='0';
      elsif started='0' then
        previous<=distance; have_previous<='1';
      elsif sample_valid='1' then
        e:=distance-FOLLOW_TARGET_MM;
        change:=0;
        if have_previous='1' then change:=distance-previous; end if;
        previous<=distance; have_previous<='1';
        adjustment:=e*FOLLOW_ERROR_GAIN+change*trend_gain;
        if e>0 and follow_accel>0 then correction<=clip(adjustment,1,follow_accel*PING_MS);
        elsif e>0 then correction<=0;
        elsif e<0 then correction<=clip(adjustment,-FOLLOW_STEP_DOWN,-1);
        else correction<=0; end if;
        apply_step<='1';
        -- Keep the goal for one shallow crossing only. Save this reading
        -- above so another short gap immediately gets normal feedback.
        -- This never bypasses the live SW4 limit or the raw stop path.
        if first_a_exit='1' and have_previous='1' and goal>0 and
           previous>=FOLLOW_TARGET_MM and distance<FOLLOW_TARGET_MM and
           distance>=FOLLOW_TARGET_MM-START_A_DIP_MM and
           change>=-START_A_MAX_CLOSING_MM then
          apply_step<='0';
        end if;
      end if;
    end if;
  end process;

  process(clk)
    variable next_goal: natural range 0 to BRANCH_SPEED_MAX;
  begin
    if rising_edge(clk) then
      if rst='1' or run='0' or held='1' or failed='1' then
        goal<=0; cap<=0; started<='0';
      elsif obstacle_enable='0' then
        -- Preload from the outgoing road limit (SW3 at D), bounded by SW4.
        -- Do not inject a zero-speed cycle when gap feedback takes over.
        -- The first valid correction ignores readings from the other lane.
        goal<=follow_max; cap<=follow_max; started<='1';
      else
        -- Do not boost on a single missing return or an invalid pulse.
        if fresh='1' and status=ECHO_VALID and goal>follow_max then
          goal<=follow_max;
        elsif misses=OBST_RESUME_FRAMES and fresh='0' then
          goal<=open_speed; started<='1';
        elsif started='0' and valid='1' then
          -- Use a reading already acquired in standby for immediate BT start.
          if distance>=FOLLOW_TARGET_MM then goal<=FOLLOW_START_SPEED; end if;
          started<='1';
        elsif apply_step='1' then
          next_goal:=clip(goal+correction,0,follow_max);
          if goal=0 and correction>0 then goal<=FOLLOW_START_SPEED;
          elsif next_goal<OBST_MIN_SPEED then
            -- Allow a low-speed correction before stopping on a small error.
            -- The independent raw range stop always has priority.
            if goal>OBST_MIN_SPEED and distance>=FOLLOW_TARGET_MM-FOLLOW_CREEP_BAND_MM then
              goal<=OBST_MIN_SPEED;
            else goal<=0; end if;
          else goal<=next_goal; end if;
        end if;
        if goal=0 then cap<=0;
        elsif ms='1' then
          if misses=OBST_RESUME_FRAMES and fresh='0' then
            cap<=clip(goal,cap-OBST_DECEL_PER_MS,cap+OPEN_ACCEL_PER_MS);
          else
            cap<=clip(goal,cap-OBST_DECEL_PER_MS,cap+follow_accel);
          end if;
        end if;
      end if;
    end if;
  end process;
end;
