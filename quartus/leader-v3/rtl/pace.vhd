library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity pace is
  port(clk,rst,run,good,fresh: in std_logic; mm: in range_t;
       lap: in lap_t; fork_to_d,after_d: in std_logic;
       peer_speed: in speed_t; cruise_cmd: out speed_t; hard_stop: out std_logic;
       ms: in std_logic; status: in echo_status_t;
       obstacle_wait,ranging_fault,display_good: out std_logic;
       display_mm: out range_t; open_speed: in road_speed_t := CRUISE;
       follow_accel: in follow_accel_t := OBST_ACCEL_PER_MS;
       follow_limit: in follow_speed_t := FOLLOW_SPEED_DEFAULT;
       trend_gain: in trend_gain_t := FOLLOW_TREND_GAIN;
       first_a_exit,obstacle_enable: in std_logic := '1');
end;
architecture rtl of pace is
  signal hold: std_logic := '0';
begin
  solo_limit: if SOLO_OBSTACLE generate
    hard_stop<='0';
    limit_speed: entity work.obstacle_limit
      port map(clk,rst,ms,run,fresh,status,mm,cruise_cmd,obstacle_wait,
               ranging_fault,display_good,display_mm,open_speed,follow_accel,
               follow_limit,trend_gain,first_a_exit,obstacle_enable);
  end generate;
  original: if not SOLO_OBSTACLE generate
  obstacle_wait<='0'; ranging_fault<='0'; display_good<=good; display_mm<=mm;
  hard_stop<=bitval(good='1' and mm<=HARD_MM);
  process(clk)
    variable base,v: integer;
    variable rear,split: boolean;
  begin
    if rising_edge(clk) then
      if rst='1' or run='0' then hold<='0';
      elsif fresh='1' and good='1' then
        if mm<=HOLD_MM then hold<='1';
        elsif mm>=RELEASE_MM then hold<='0'; end if;
      end if;
      split:=PAIRED and inner_at(lap,LEADER)/=inner_at(lap,FOLLOWER);
      rear:=SLAVE_CAR;
      if split then
        if after_d='1' then rear:=not inner_at(lap,ROLE);
        else rear:=inner_at(lap,ROLE); end if;
      end if;
      base:=CRUISE;
      if split and fork_to_d='1' then
        if inner_at(lap,ROLE) then base:=PASS_SPEED; else base:=YIELD_SPEED; end if;
      elsif PAIRED and rear then base:=CATCH_SPEED;
      end if;
      v:=base;
      if good='1' and mm<CAPTURE_MM then
        if PAIRED and rear and not (split and fork_to_d='1') then
          -- Peer speed is feedforward, ultrasound corrects the residual gap.
          v:=clip(peer_speed+(mm-GAP_MM)*GAP_GAIN,0,base);
        else
          -- A stationary book at the target distance brings the car to rest.
          v:=clip((mm-GAP_MM)*GAP_GAIN,0,base);
        end if;
      end if;
      if hold='1' or (good='1' and mm<=HOLD_MM) or run='0' or
         (STRICT_ECHO and good='0') then v:=0; end if;
      cruise_cmd<=clip(v,0,WHEEL_MAX);
    end if;
  end process;
  end generate;
end;
