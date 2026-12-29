library ieee;
use ieee.std_logic_1164.all;
use work.config.all;

-- Physical KEY0 is reset_n, physical KEY1 is key0_n in the original QSF.
-- Retain the selected speed across race resets, until reconfiguration.
entity speed_keys is
  port(clk,ms,key_down_n,key_up_n,up_press : in std_logic;
       page : in edit_page_t;
       reset_request,run_press : out std_logic;
       setting : out open_speed_t;
       follow_accel : out follow_accel_t;
       pass_limit,yield_limit : out road_speed_t;
       follow_limit : out follow_speed_t;
       trend_gain : out trend_gain_t;
       shown : out natural range 0 to BRANCH_SPEED_MAX);
end;
architecture rtl of speed_keys is
  signal meta,sync : std_logic_vector(1 downto 0) := "11";
  signal down_stable : std_logic := '1';
  signal age,exit_age : natural range 0 to KEY_MS-1 := 0;
  signal suppress : std_logic := '0';
  signal value : open_speed_t := OPEN_SPEED_DEFAULT;
  signal accel : follow_accel_t := OBST_ACCEL_PER_MS;
  signal passing : road_speed_t := PASS_DEFAULT;
  signal yielding : road_speed_t := YIELD_DEFAULT;
  signal following : follow_speed_t := FOLLOW_SPEED_DEFAULT;
  signal trend : trend_gain_t := FOLLOW_TREND_GAIN;
  signal edit : std_logic;
begin
  assert BRANCH_SPEED_MIN<=OPEN_SPEED_MIN and BRANCH_SPEED_MAX>=OPEN_SPEED_MAX
    and BRANCH_SPEED_MAX<=WHEEL_MAX severity failure;
  assert OPEN_SPEED_MIN<=OPEN_SPEED_DEFAULT and OPEN_SPEED_DEFAULT<=OPEN_SPEED_MAX
    and OPEN_SPEED_MIN>=LAP2_B_APPROACH_SPEED and OPEN_SPEED_MIN>=B_SPEED
    and OPEN_SPEED_MIN>=LAP2_B_LOCK_SPEED and OPEN_SPEED_MIN>=LAP3_OUTER_B_SPEED
    and OPEN_SPEED_MAX<=WHEEL_MAX and OPEN_SPEED_MAX>=CRUISE severity failure;
  setting<=value;
  follow_accel<=accel;
  pass_limit<=passing;
  yield_limit<=yielding;
  follow_limit<=following;
  trend_gain<=trend;
  edit<=bitval(page/=VIEW_ONLY);
  with page select shown<=accel when EDIT_ACCEL, passing when EDIT_PASS,
                          yielding when EDIT_YIELD, following when EDIT_FOLLOW_SPEED,
                          trend when EDIT_TREND, value when others;
  run_press<=up_press and not edit and not suppress;
  process(clk)
    variable direction : integer range -1 to 1;
  begin
    if rising_edge(clk) then
      direction:=0;
      meta<=key_up_n & key_down_n;
      sync<=meta;
      reset_request<=not sync(0) and not edit and not suppress;
      -- Do not turn the last edit press into reset or start on leaving a page.
      if edit='1' then
        suppress<='1'; exit_age<=0;
      elsif suppress='1' then
        if sync/="11" then exit_age<=0;
        elsif ms='1' then
          if exit_age=KEY_MS-1 then suppress<='0'; exit_age<=0;
          else exit_age<=exit_age+1; end if;
        end if;
      end if;
      if edit='1' and up_press='1' and sync(0)='1' then
        direction:=1;
      end if;
      -- A reset from a fault page can return the display to an edit page
      -- while KEY0 is still held. Consume the press until debounced release.
      if edit='0' and sync(0)='0' then
        down_stable<='0'; age<=0;
      elsif ms='1' then
        if sync(0)=down_stable then age<=0;
        elsif age=KEY_MS-1 then
          age<=0; down_stable<=sync(0);
          if edit='1' and sync="10" and up_press='0' then
            direction:=-1;
          end if;
        else age<=age+1; end if;
      end if;
      if direction/=0 then
        case page is
          when EDIT_OPEN =>
            value<=clip(value+direction*OPEN_SPEED_STEP,OPEN_SPEED_MIN,OPEN_SPEED_MAX);
          when EDIT_ACCEL =>
            accel<=clip(accel+direction*FOLLOW_ACCEL_STEP,follow_accel_t'low,follow_accel_t'high);
          when EDIT_PASS =>
            passing<=clip(passing+direction*OPEN_SPEED_STEP,PASS_MIN,PASS_MAX);
          when EDIT_YIELD =>
            yielding<=clip(yielding+direction*OPEN_SPEED_STEP,YIELD_MIN,YIELD_MAX);
          when EDIT_FOLLOW_SPEED =>
            following<=clip(following+direction*FOLLOW_SPEED_STEP,follow_speed_t'low,follow_speed_t'high);
          when EDIT_TREND =>
            trend<=clip(trend+direction*FOLLOW_TREND_STEP,trend_gain_t'low,trend_gain_t'high);
          when others => null;
        end case;
      end if;
    end if;
  end process;
end;
