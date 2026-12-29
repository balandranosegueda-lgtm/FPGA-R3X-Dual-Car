library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity car_top is
  port(clk,key0_n,reset_n: in std_logic;
       sw: in std_logic_vector(5 downto 0);
       enc_a_a,enc_a_b,enc_b_a,enc_b_b,gray_out,us_echo,uart_rx: in std_logic;
       gray_ad2,gray_ad1,gray_ad0,us_trig,uart_tx: out std_logic;
       motor_a_pwm,motor_a_in1,motor_a_in2: out std_logic;
       motor_b_pwm,motor_b_in1,motor_b_in2,motor_stby: out std_logic;
       led,seg: out byte_t; sel: out std_logic_vector(5 downto 0);
       buzzer_n: out std_logic);
end;
architecture rtl of car_top is
  constant COURSE_ACTIVE : boolean := PROFILE=SOLO and SOLO_COURSE_ENABLED;
  constant A_MARK_ONLY : boolean := PROFILE=SOLO and (SOLO_A_MARK_ONLY or COURSE_ACTIVE);
  signal reset_pipe: std_logic_vector(7 downto 0) := (others=>'1');
  signal rst,us,ms,sample,step,update,press: std_logic := '0';
  signal raw_in,pins: std_logic_vector(12 downto 0);
  signal enc_raw: std_logic_vector(3 downto 0);
  signal motor_l,motor_r: std_logic_vector(2 downto 0);
  signal addr: std_logic_vector(2 downto 0);
  signal bits,lamps: byte_t;
  signal last_seen,before_gap: byte_t := x"00";
  signal gap_ms,peak_ms: natural range 0 to LOST_MS := 0;
  signal diagnostic,inhibit: std_logic;
  signal reset_request,up_press,bt_reset : std_logic := '0';
  signal page : edit_page_t := VIEW_ONLY;
  signal edit_value : natural range 0 to BRANCH_SPEED_MAX;
  signal follow_accel : follow_accel_t := OBST_ACCEL_PER_MS;
  signal follow_limit : follow_speed_t := FOLLOW_SPEED_DEFAULT;
  signal trend_gain : trend_gain_t := FOLLOW_TREND_GAIN;
  signal pass_limit,yield_limit,road_limit : road_speed_t := OPEN_SPEED_DEFAULT;
  signal open_speed : open_speed_t := OPEN_SPEED_DEFAULT;
  signal dl,dr: count_t;
  signal pl,pr,display: unsigned(15 downto 0);
  signal idle_counts: unsigned(15 downto 0) := (others=>'0');
  signal err_l,err_r,valid,visible,marker,lost: std_logic;
  signal clear_of_a: std_logic;
  signal mm,peer_mm,panel_mm: range_t;
  signal echo_status: echo_status_t;
  signal obstacle_wait,ranging_fault,panel_good,show_lap,dash_low: std_logic;
  signal good,fresh,bad,hard: std_logic;
  signal lap,peer_lap: lap_t;
  signal inside,fork_zone,branch,after_d,clear_d,guard,finish,missed: std_logic;
  signal live,peer_clear,run,alarm,drive,pi_en: std_logic;
  signal bt_permit,bt_start_pulse,bt_seen,start_press,motion_permit: std_logic;
  signal bt_led_timer : natural range 0 to BT_ACTIVITY_LED_MS := 0;
  signal manual_permit : std_logic := '0';
  signal course_mode_b,course_single_lap: std_logic;
  signal state,peer: state_t;
  signal reason,course_fault: fault_t;
  signal steer,drive_steer,course_cap,vel_l,vel_r,peer_speed,pace_cmd,mean: speed_t;
  signal course_locked,a_armed,inner_light,first_a_exit,obstacle_enable: std_logic;
  signal course_count,course_b,course_d,course_a: natural range 0 to COURSE_COUNT_LIMIT;
  type line_loss_mode_t is (LINE_NORMAL,LINE_REDUCING,LINE_RECOVERING);
  signal line_loss_mode : line_loss_mode_t := LINE_NORMAL;
  signal line_speed_cap : natural range 0 to WHEEL_MAX := WHEEL_MAX;
  signal line_half_speed : natural range 0 to WHEEL_MAX/2 := 0;
  signal line_loss_fraction : natural range 0 to LINE_LOSS_RAMP_MS-1 := 0;
  signal base_for_drive : speed_t := 0;
  signal tl,tr: speed_t := 0;
  signal cmd_l,cmd_r,pi_l,pi_r: duty_t;
begin
  assert HARD_MM<HOLD_MM and HOLD_MM<RELEASE_MM and RELEASE_MM<=GAP_MM
    and GAP_MM<CAPTURE_MM severity failure;
  assert LINK_MS>FRAME_MS*2 and START_ACK_MS>FRAME_MS*3 severity failure;
  assert D_IN_MM<INNER_MM and D_OUT_MM<OUTER_MM and
    FORK_BEGIN_MM<FORK_END_MM and FORK_END_MM<D_IN_MM severity failure;
  assert WHEEL_MAX>=CRUISE severity failure;
  assert LOST_MS<=2000 severity failure;
  assert FF_BASE_L*256+4095*FF_GAIN_L+8190*KP<16777216 and
         FF_BASE_R*256+4095*FF_GAIN_R+8190*KP<16777216 severity failure;
  assert SETTLE_US>=2 and CLK_HZ/PWM_HZ>=10 and CLK_HZ/PWM_HZ<524000 severity failure;
  map_check: for i in 0 to 7 generate
    pairs: for j in 0 to 7 generate
      assert i=j or GRAY_MAP(i)/=GRAY_MAP(j) severity failure;
    end generate;
  end generate;
  -- The panel synchronizes physical KEY0 before applying its mode.
  process(clk) begin
    if rising_edge(clk) then
      if reset_request='1' and not SLAVE_CAR then reset_pipe<=(others=>'1');
      else reset_pipe<=reset_pipe(6 downto 0) & '0'; end if;
      bt_reset<=rst or inhibit;
    end if;
  end process;
  rst<=reset_pipe(7);
  timebase: entity work.tick_gen port map(clk,rst,us,ms,sample);
  -- Pack physical right B/A then physical left B/A before synchronizing.
  enc_raw<=enc_b_b & enc_b_a & enc_a_b & enc_a_a when A_ON_LEFT else
           enc_a_b & enc_a_a & enc_b_b & enc_b_a;
  raw_in<=sw & uart_rx & us_echo & gray_out & enc_raw;
  io: entity work.inputs port map(clk,ms,key0_n,raw_in,pins,up_press);
  -- Only 000000 can start a race. Each individual switch edits one value
  -- in IDLE. While driving, SW3 still selects the live speed display.
  page<=VIEW_ONLY when state/=IDLE else
        EDIT_OPEN when pins(12 downto 7)="000001" else
        EDIT_ACCEL when pins(12 downto 7)="000010" else
        EDIT_PASS when pins(12 downto 7)="000100" else
        EDIT_YIELD when pins(12 downto 7)="001000" else
        EDIT_FOLLOW_SPEED when pins(12 downto 7)="010000" else
        EDIT_TREND when pins(12 downto 7)="100000" else VIEW_ONLY;
  adjust: entity work.speed_keys
    port map(clk,ms,reset_n,key0_n,up_press,page,reset_request,press,open_speed,
             follow_accel,pass_limit,yield_limit,follow_limit,trend_gain,edit_value);
  process(clk) begin
    if rising_edge(clk) then
      step<=sample; update<=step;
      mean<=(vel_l+vel_r)/2;
      idle_counts<=resize(shift_right(resize(pl,17)+resize(pr,17),1),16);
    end if;
  end process;
  left_ab: entity work.encoder_ab generic map(ENC_INV_L)
    port map(clk,rst,sample,pins(0),pins(1),dl,pl,err_l);
  right_ab: entity work.encoder_ab generic map(ENC_INV_R)
    port map(clk,rst,sample,pins(2),pins(3),dr,pr,err_r);
  scanner: entity work.gray_scan port map(clk,rst,us,pins(4),addr,bits,valid);
  gray_ad2<=addr(2); gray_ad1<=addr(1); gray_ad0<=addr(0);
  tracker: entity work.line_follow generic map(FULL_BLACK_MARK=>A_MARK_ONLY)
    port map(clk,rst,ms,valid,bits,fork_zone,inside,steer,marker,lost,visible,gap_ms,motion_permit);
  clear_of_a<=bitval(bits/=x"00" and bits/=x"FF");
  diagnostic<=pins(7);
  inhibit<=diagnostic or bitval(state=IDLE and pins(12 downto 7)/="000000");
  -- Capture the nonzero frame immediately before the longest gap.
  -- GO ends one clock after lost asserts. Keep the snapshot until reset.
  process(clk) begin
    if rising_edge(clk) then
      if rst='1' then
        peak_ms<=0; last_seen<=x"00"; before_gap<=x"00";
      elsif state=IDLE or run='1' then
        if valid='1' and visible='1' then last_seen<=bits; end if;
        if run='1' and gap_ms>peak_ms then
          peak_ms<=gap_ms; before_gap<=last_seen;
        end if;
      end if;
    end if;
  end process;
  sonar_enabled: if ULTRASONIC_ENABLED generate
    sonar: entity work.sr04_core port map(clk,rst,us,pins(5),us_trig,mm,good,fresh,bad,echo_status);
  end generate;
  sonar_disabled: if not ULTRASONIC_ENABLED generate
    us_trig<='0'; echo_status<=ECHO_MISSING;
    mm<=0;
    good<='0';
    fresh<='0';
    bad<='0';
  end generate;
  assert not (BT_FOLLOWER_CONTROL and BT_LEADER_CONTROL) severity failure;
  bt_leader: if BT_LEADER_CONTROL generate
    -- Start only from the panel. Incoming bytes cannot arm or pause this car.
    bt_start_pulse<='0'; motion_permit<='1'; start_press<=press;
    course_mode_b<='0'; course_single_lap<='0'; -- LEAD_PLAN, three laps
    live<='0'; peer<=IDLE; peer_lap<=1; peer_clear<='0'; peer_speed<=0; peer_mm<=0;
    sender: entity work.bt_leader_tx
      port map(clk=>clk,reset_race=>rst,run=>run,drive=>drive,
               tx=>uart_tx,activity=>bt_seen);
  end generate;
  bt_follower: if BT_FOLLOWER_CONTROL generate
    receiver: entity work.bt_run_rx
      port map(clk=>clk,rst=>bt_reset,rx=>pins(6),run_enable=>bt_permit,start_pulse=>bt_start_pulse,activity_seen=>bt_seen);
    motion_permit<=bt_permit or manual_permit;
    start_press<=press;
    process(clk) begin
      if rising_edge(clk) then
        if rst='1' or inhibit='1' then manual_permit<='0';
        elsif bt_seen='1' then manual_permit<='0';
        elsif press='1' and state=IDLE and inhibit='0' then manual_permit<='1'; end if;
      end if;
    end process;
    course_mode_b<='0';
    course_single_lap<='0'; -- outer, inner, outer
    uart_tx<='1';
    live<='0'; peer<=IDLE; peer_lap<=1; peer_clear<='0'; peer_speed<=0; peer_mm<=0;
  end generate;
  legacy_radio: if not BT_FOLLOWER_CONTROL and not BT_LEADER_CONTROL generate
    link: entity work.radio generic map(ROLE=FOLLOWER)
      port map(clk,rst,ms,pins(6),uart_tx,state,lap,clear_d,mean,mm,
               live,peer,peer_lap,peer_clear,peer_speed,peer_mm);
    motion_permit<='1'; start_press<=press; bt_seen<='0';
    course_mode_b<=pins(8); course_single_lap<=pins(9);
  end generate;

  process(clk)
  begin
    if rising_edge(clk) then
      if rst='1' then bt_led_timer<=0;
      elsif bt_seen='1' then bt_led_timer<=BT_ACTIVITY_LED_MS;
      elsif ms='1' and bt_led_timer>0 then bt_led_timer<=bt_led_timer-1;
      end if;
    end if;
  end process;
  race_mode: if PROFILE=SOLO or PROFILE=PAIR_ONE or PROFILE=PAIR_THREE generate
  begin
    solo_nav: if COURSE_ACTIVE generate
      nav: entity work.solo_course
        port map(clk=>clk,rst=>rst,run=>run,ms=>ms,step=>step,valid=>valid,
                 mark_a=>marker,bits=>bits,mode_b=>course_mode_b,single_lap=>course_single_lap,
                 dl=>dl,dr=>dr,normal_steer=>steer,lap=>lap,
                 inner_section=>inner_light,b_locked=>course_locked,a_armed=>a_armed,
                 finish=>finish,fault=>course_fault,steer=>drive_steer,speed_cap=>course_cap,
                 lap_count=>course_count,b_count=>course_b,d_count=>course_d,a_count=>course_a,
                 open_speed=>open_speed,pass_limit=>pass_limit,yield_limit=>yield_limit,
                 road_limit=>road_limit,first_a_exit=>first_a_exit,
                 obstacle_enable=>obstacle_enable);
      fork_zone<='0'; inside<='0'; branch<='0'; after_d<='0';
      clear_d<='0'; guard<='0'; missed<='0';
    end generate;
    legacy_nav: if not COURSE_ACTIVE generate
      nav: entity work.route generic map(A_MARK_ONLY=>A_MARK_ONLY)
        port map(clk,rst,run,step,marker,dl,dr,lap,
                 inside,fork_zone,branch,after_d,clear_d,guard,finish,missed,ms,clear_of_a);
      inner_light<=branch and inside;
      drive_steer<=steer; course_cap<=WHEEL_MAX; course_fault<=OK;
      road_limit<=open_speed;
      course_locked<='0'; a_armed<='0'; first_a_exit<='0'; obstacle_enable<='1';
      course_count<=0; course_b<=0; course_d<=0; course_a<=0;
    end generate;
    speed_plan: entity work.pace port map(clk,rst,run,good,fresh,mm,lap,
              branch,after_d,peer_speed,pace_cmd,hard,ms,echo_status,
              obstacle_wait,ranging_fault,panel_good,panel_mm,road_limit,follow_accel,
              follow_limit,trend_gain,first_a_exit,obstacle_enable);
    supervisor: entity work.race_fsm port map(clk,rst,ms,start_press,visible,lost,good,bad,hard,
              finish,missed,guard,live,peer,lap,peer_lap,peer_clear,
              tl,tr,vel_l,vel_r,state,reason,run,inhibit,course_fault,obstacle_wait,ranging_fault,motion_permit,bt_start_pulse);
    process(clk)
      variable base,turn: speed_t;
      variable frac_next: natural range 0 to WHEEL_MAX/2+LINE_LOSS_RAMP_MS-1;
      variable dec_step: natural range 0 to 2;
      variable current_base: natural range 0 to WHEEL_MAX;
    begin
      if rising_edge(clk) then
        if rst='1' then
          line_loss_mode<=LINE_NORMAL;
          line_speed_cap<=WHEEL_MAX;
          line_half_speed<=0;
          line_loss_fraction<=0;
        elsif ms='1' then
          current_base:=clip(base_for_drive,0,WHEEL_MAX);
          if gap_ms=0 then
            line_loss_fraction<=0;
            case line_loss_mode is
              when LINE_REDUCING => line_loss_mode<=LINE_RECOVERING;
              when LINE_RECOVERING =>
                if line_speed_cap+LINE_RECOVER_PER_MS>=current_base then
                  line_speed_cap<=current_base; line_loss_mode<=LINE_NORMAL;
                else line_speed_cap<=line_speed_cap+LINE_RECOVER_PER_MS; end if;
              when others => line_speed_cap<=current_base;
            end case;
          elsif line_loss_mode=LINE_NORMAL or line_loss_mode=LINE_RECOVERING then
            line_loss_mode<=LINE_REDUCING;
            line_speed_cap<=current_base;
            line_half_speed<=current_base/2;
            line_loss_fraction<=0;
          else
            frac_next:=line_loss_fraction+line_half_speed;
            if frac_next>=2*LINE_LOSS_RAMP_MS then
              dec_step:=2; line_loss_fraction<=frac_next-2*LINE_LOSS_RAMP_MS;
            elsif frac_next>=LINE_LOSS_RAMP_MS then
              dec_step:=1; line_loss_fraction<=frac_next-LINE_LOSS_RAMP_MS;
            else dec_step:=0; line_loss_fraction<=frac_next; end if;
            if current_base<line_speed_cap then line_speed_cap<=current_base;
            elsif line_speed_cap<=line_half_speed+dec_step then
              line_speed_cap<=line_half_speed;
            else line_speed_cap<=line_speed_cap-dec_step; end if;
          end if;
        end if;
        if run='0' or base_for_drive=0 or diagnostic='1' or lost='1' then tl<=0; tr<=0;
        else
          base:=base_for_drive;
          if line_loss_mode/=LINE_NORMAL and base>line_speed_cap then
            base:=line_speed_cap;
          end if;
          turn:=drive_steer;
          -- At low caps keep the mean within the limit even when the inner
          -- wheel saturates at zero. Steering sign always comes from v4.
          if SOLO_OBSTACLE and pace_cmd<course_cap then
            turn:=clip(drive_steer,-base,base);
          end if;
          tl<=clip(base+turn,0,WHEEL_MAX);
          tr<=clip(base-turn,0,WHEEL_MAX);
        end if;
      end if;
    end process;
    process(clk) begin
      if rising_edge(clk) then
        if rst='1' or run='0' or diagnostic='1' or lost='1' then
          base_for_drive<=0;
        else base_for_drive<=clip(pace_cmd,0,course_cap); end if;
      end if;
    end process;
    -- SW0 selects a safe sensor diagnostic view and inhibits both motors.
    drive<=run and not obstacle_wait and not ranging_fault and not rst and not hard and not lost and bitval(pace_cmd>0) and not diagnostic;
    pi_en<=drive;
    cmd_l<=pi_l; cmd_r<=pi_r;
    alarm<=bitval(state=DONE or state=FAULT);
    lamps<=bitval(bt_led_timer>0) & bitval(state=DONE or state=FAULT) & a_armed & course_locked & visible &
           bitval(lap=3) & bitval(lap=2) & inner_light when COURSE_ACTIVE else
           bitval(state=FAULT) & bitval(state=DONE) & live & good & visible &
           bitval(lap=3) & bitval(lap=2) & inner_light;
    -- Tuning pages are available only in IDLE. 0111 always shows the raw mask.
    show_lap<=bitval(SOLO_OBSTACLE and diagnostic='0' and reason=OK and page=VIEW_ONLY);
    dash_low<=show_lap and not pins(10) and not panel_good;
    display<=to_unsigned(edit_value,16) when page/=VIEW_ONLY else
             to_unsigned(open_speed,16) when pins(10 downto 7)="0001" else
             to_unsigned(50000+to_integer(unsigned(bits)),16) when pins(10 downto 7)="0111" else
             to_unsigned(course_a,16) when COURSE_ACTIVE and diagnostic='1' and pins(10 downto 8)="111" else
             to_unsigned(course_d,16) when COURSE_ACTIVE and diagnostic='1' and pins(10 downto 8)="110" else
             to_unsigned(course_b,16) when COURSE_ACTIVE and diagnostic='1' and pins(10 downto 8)="101" else
             idle_counts when COURSE_ACTIVE and diagnostic='1' and pins(10 downto 8)="100" and state=IDLE else
             to_unsigned(course_count,16) when COURSE_ACTIVE and diagnostic='1' and pins(10 downto 8)="100" else
             to_unsigned(52000+peak_ms,16) when diagnostic='1' and pins(9)='1' else
             to_unsigned(51000+to_integer(unsigned(before_gap)),16) when diagnostic='1' and pins(8)='1' else
             to_unsigned(60000+fault_t'pos(reason),16) when reason/=OK else
             to_unsigned(panel_mm,16) when SOLO_OBSTACLE and pins(10)='0' else
             to_unsigned(abs(mean),16) when SOLO_OBSTACLE else
             to_unsigned(10000*lap+abs(mean),16);
  end generate;
  left_pi: entity work.speed_pi generic map(FF_BASE_L,FF_GAIN_L)
    port map(clk,rst,update,pi_en,dl,tl,vel_l,pi_l);
  right_pi: entity work.speed_pi generic map(FF_BASE_R,FF_GAIN_R)
    port map(clk,rst,update,pi_en,dr,tr,vel_r,pi_r);
  left_motor: entity work.motor_pwm generic map(MOTOR_INV_L)
    port map(clk,rst,ms,drive,cmd_l,motor_l(2),motor_l(1),motor_l(0));
  right_motor: entity work.motor_pwm generic map(MOTOR_INV_R)
    port map(clk,rst,ms,drive,cmd_r,motor_r(2),motor_r(1),motor_r(0));
  motor_a_pwm<=motor_l(2) when A_ON_LEFT else motor_r(2);
  motor_a_in1<=motor_l(1) when A_ON_LEFT else motor_r(1);
  motor_a_in2<=motor_l(0) when A_ON_LEFT else motor_r(0);
  motor_b_pwm<=motor_r(2) when A_ON_LEFT else motor_l(2);
  motor_b_in1<=motor_r(1) when A_ON_LEFT else motor_l(1);
  motor_b_in2<=motor_r(0) when A_ON_LEFT else motor_l(0);
  motor_stby<=drive and bitval(cmd_l/=0 or cmd_r/=0);
  led<=lamps when LED_ON='1' else not lamps;
  panel: entity work.dashboard port map(clk,rst,us,ms,display,alarm,seg,sel,buzzer_n,lap,show_lap,dash_low);
end;



