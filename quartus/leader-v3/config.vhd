library ieee;
use ieee.std_logic_1164.all;

-- R3X tuning panel. Units: mm, ms, mm/s, signed duty in permille.
-- Edit this file and rebuild. Pin locations are in car.qsf.
package config is
  type profile_t is (SOLO, PAIR_ONE, PAIR_THREE);
  type role_t is (LEADER, FOLLOWER);
  constant PROFILE : profile_t := SOLO;
  constant ROLE : role_t := LEADER;
  constant PAIRED : boolean := PROFILE = PAIR_ONE or PROFILE = PAIR_THREE;
  constant SLAVE_CAR : boolean := PAIRED and ROLE = FOLLOWER;

  -- Index 1..3. '1' = inner BF D, '0' = outer BC D.
  subtype plan_t is std_logic_vector(1 to 3);
  constant SOLO_PLAN : plan_t := "000";
  constant LEAD_PLAN : plan_t := "001";
  constant FOLLOW_PLAN : plan_t := "010";
  constant ONE_PLAN : plan_t := "000";
  constant SOLO_LAPS : integer range 1 to 3 := 1;
  constant TEAM_LAPS : integer range 1 to 3 := 3;

  constant CLK_HZ : positive := 50000000;
  constant PWM_HZ : positive := 20000;
  constant WINDOW_MS : positive := 10;
  constant KEY_MS : positive := 15;
  constant REVERSE_MS : positive := 100;
  constant RACE_START_DELAY_MS : positive := 1000;
  -- Motor outputs and encoder inputs follow the same physical wheel.
  constant A_ON_LEFT : boolean := false;
  constant MOTOR_INV_L : boolean := true;
  constant MOTOR_INV_R : boolean := false;
  constant ENC_INV_L : boolean := false;
  constant ENC_INV_R : boolean := true;
  -- PLACEHOLDER. Count all AB edges over 1 metre before enabling control.
  constant COUNTS_M : integer range 1000 to 30000 := 5000;
  constant CRUISE : integer range 300 to 1000 := 700;
  -- SW0..5: cruise, acceleration, pass, yield, follow ceiling, trend gain.
  -- In IDLE, KEY0 decreases and KEY1 increases. Start with all six down.
  constant OPEN_SPEED_MIN : positive := 850;
  constant OPEN_SPEED_MAX : positive := 1200;
  constant OPEN_SPEED_DEFAULT : positive := 850;
  constant OPEN_SPEED_STEP : positive := 5;
  subtype open_speed_t is integer range OPEN_SPEED_MIN to OPEN_SPEED_MAX;
  constant OPEN_ACCEL_PER_MS : positive := 5;
  -- Independent speed ceilings between leaving the B lock and exiting D.
  constant BRANCH_SPEED_MIN : positive := 300;
  constant BRANCH_SPEED_MAX : positive := 1300;
  subtype road_speed_t is integer range BRANCH_SPEED_MIN to BRANCH_SPEED_MAX;
  constant PASS_MIN : positive := 800;
  constant PASS_MAX : positive := 1300;
  constant PASS_DEFAULT : road_speed_t := 900;
  constant YIELD_MIN : positive := 300;
  constant YIELD_MAX : positive := 700;
  constant YIELD_DEFAULT : road_speed_t := 450;
  subtype follow_accel_t is integer range 0 to 10;
  constant FOLLOW_ACCEL_STEP : positive := 1;
  type edit_page_t is (VIEW_ONLY, EDIT_OPEN, EDIT_ACCEL, EDIT_PASS, EDIT_YIELD,
                       EDIT_FOLLOW_SPEED, EDIT_TREND);
  constant PASS_SPEED : integer range 300 to 1000 := 460;
  constant YIELD_SPEED : integer range 300 to 1000 := 300;
  constant CATCH_SPEED : integer range 300 to 1000 := 470;
  constant WHEEL_MAX : integer range 300 to 2000 := 1300;
  constant MAX_DUTY : integer range 1 to 1000 := 720;
  -- Feedforward and PI. Gains use /256. Integral gain per window.
  constant FF_BASE : natural := 115;
  constant FF_GAIN : natural := 110;
  constant FF_BASE_L : natural := 115;
  constant FF_GAIN_L : natural := 110;
  constant FF_BASE_R : natural := 100; -- stronger right-wheel feedforward reduction after straight-test feedback
  constant FF_GAIN_R : natural := 96;
  constant KP : natural := 90;
  constant KI : natural := 12;
  constant I_LIMIT : natural := 300;
  constant WRONG_WAY_MM_S : natural := 100;
  constant STALL_MS : positive := 450;
  constant RUN_LIMIT_MS : positive := 90000;

  -- Gray bit 0 is physical left. Map address 0..7 to physical bit.
  type map_t is array(0 to 7) of integer range 0 to 7;
  constant GRAY_MAP : map_t := (0,1,2,3,4,5,6,7);
  constant BLACK_LEVEL : std_logic := '1';
  constant SETTLE_US : positive := 40;
  constant TURN_GAIN : natural := 90;
  -- Continuous empty-scan time before stopping, in milliseconds.
  type timeout_map_t is array(profile_t) of positive;
  constant LINE_TIMEOUT : timeout_map_t := (SOLO=>1500, others=>65);
  constant LOST_MS : positive := LINE_TIMEOUT(PROFILE);
  constant LINE_LOSS_RAMP_MS : positive := 700;
  constant LINE_LOSS_MIN_PERMILLE : positive := 500;
  constant LINE_RECOVER_PER_MS : positive := 3;
  constant MARK_WIDTH : integer range 2 to 8 := 6;
  constant MARK_FRAMES : positive := 3;
  constant SOLO_A_MARK_ONLY : boolean := true;
  constant A_CLEAR_MS : positive := 200;
  -- Solo course tuning. Distance is the mean of the two decoded AB counts.
  -- These starting windows are estimates. Calibrate B, D and A on the track.
  constant SOLO_COURSE_ENABLED : boolean := true;
  constant SOLO_MODE_A : plan_t := LEAD_PLAN;
  constant SOLO_MODE_B : plan_t := "101";
  constant COURSE_COUNT_LIMIT : positive := 60000;
  constant B_OPEN_COUNTS : natural := 850;
  constant B_CLOSE_COUNTS : positive := 3800;
  -- Leader V3 starts on A. Count distance from run, without seeking another stripe.
  constant FOLLOW_SYNC_START_A : boolean := false;
  constant START_A_SEARCH_COUNTS : positive := 2*B_CLOSE_COUNTS; -- provisional missing-mark guard
  constant B_LOCK_MAX_COUNTS : positive := 1800;
  constant B_EXIT_COUNTS : positive := 450;
  constant B_CONFIRM_FRAMES : positive := 3;
  constant B_CLEAR_FRAMES : positive := 18;
  constant B_SPLIT_WIDTH : positive := 1;
  constant B_JOIN_WIDTH : positive := 3;
  constant B_BIAS_ERROR : natural := 2;
  constant B_TRACK_JUMP : positive := 4; -- half a sensor pitch per error unit
  constant B_CENTER_ERROR : natural := 3;
  constant B_SPEED : positive := 420;
  -- On lap 3, approach B faster to close the gap, then keep a small boost
  -- while the selected branch is being locked.
  constant PASS_B_APPROACH_SPEED : positive := 520;
  constant PASS_B_LOCK_SPEED : positive := 460;
  constant YIELD_B_SPEED : positive := 350;
  constant D_IN_OPEN_FROM_B : positive := 5500;
  constant D_IN_CLOSE_FROM_B : positive := 11500;
  constant D_OUT_OPEN_FROM_B : positive := 8200;
  constant D_OUT_CLOSE_FROM_B : positive := 16500;
  constant D_CONFIRM_FRAMES : positive := 3;
  constant D_CLEAR_FRAMES : positive := 18;
  constant A_IN_OPEN_COUNTS : positive := 18500;
  constant A_OUT_OPEN_COUNTS : positive := 20500;
  constant A_IN_SLOW_COUNTS : positive := 30000;
  constant A_OUT_SLOW_COUNTS : positive := 34500;
  constant A_FINISH_SPEED : positive := 350;
  constant COURSE_RAMP_MM_S_PER_MS : positive := 4;
  -- A->B is tangent at A in the drawing. Tune fork and merge windows.
  constant FORK_BEGIN_MM : natural := 0;
  constant FORK_END_MM : positive := 290;
  constant D_IN_MM : positive := 1542;
  constant D_OUT_MM : positive := 2142;
  constant INNER_MM : positive := 4885;
  constant OUTER_MM : positive := 5485;
  constant A_EARLY_MM : natural := 550;
  constant A_LATE_MM : positive := 450;
  constant ODOM_ONLY : boolean := false;
  constant STOP_LEAD_MM : natural := 0; -- only for odometry finish
  constant START_OFFSET_MM : natural := 380; -- follower sensor to leader sensor
  constant MERGE_GUARD_MM : natural := 260;
  constant CLEAR_MM : natural := 300;

  -- Paired profiles use distance for following. Solo can run without it.
  constant BT_ACTIVITY_LED_MS : positive := 500;
  -- Standalone leader: local KEY1, raw byte commands, no peer handshake.
  constant BT_LEADER_CONTROL : boolean := true;
  constant BT_FOLLOWER_CONTROL : boolean := false;
  constant BT_BURST_BYTES : positive := 5; -- contiguous UART frames per command
  constant BT_GO_BYTE : std_logic_vector(7 downto 0) := x"01";
  constant BT_STOP_BYTE : std_logic_vector(7 downto 0) := x"02";
  constant SOLO_ULTRASONIC : boolean := true;
  constant SOLO_OBSTACLE : boolean := PROFILE=SOLO and SOLO_ULTRASONIC;
  type echo_status_t is (ECHO_VALID, ECHO_MISSING, ECHO_INVALID, ECHO_BEYOND);
  -- Solo only. No changes to the paired gap controller.
  -- Distance feedback, updated once per valid ultrasonic measurement.
  constant FOLLOW_TARGET_MM : positive := 200;
  -- First departure from A only. Ignore one small dip below the target.
  constant START_A_DIP_MM : natural := 10; -- 0 disables
  constant START_A_MAX_CLOSING_MM : natural := 20; -- per valid ping
  -- Incremental gap control. Gains refer to one 65 ms measurement.
  constant FOLLOW_ERROR_GAIN : positive := 1;
  subtype follow_speed_t is integer range 600 to 900;
  constant FOLLOW_SPEED_DEFAULT : follow_speed_t := 800;
  constant FOLLOW_SPEED_STEP : positive := 5;
  subtype trend_gain_t is integer range 3 to 20;
  constant FOLLOW_TREND_GAIN : trend_gain_t := 10;
  constant FOLLOW_TREND_STEP : positive := 1;
  -- Positive step limit is the selected acceleration times PING_MS.
  constant FOLLOW_STEP_DOWN : positive := 500;
  constant FOLLOW_JUMP_MM : positive := 55; -- suppress lone long readings
  constant FOLLOW_CREEP_BAND_MM : natural := 15;
  constant FOLLOW_START_SPEED : positive := 120;
  constant OBST_STOP_MM : positive := 150;
  constant OBST_RESUME_MM : positive := 200;
  constant OBST_RESUME_FRAMES : positive := 3;
  constant OBST_STALE_MS : positive := 250;
  constant OBST_MIN_SPEED : positive := 100; -- do not drive below this goal
  constant OBST_DECEL_PER_MS : positive := 10;
  constant OBST_ACCEL_PER_MS : follow_accel_t := 6;
  constant ULTRASONIC_ENABLED : boolean := PAIRED or SOLO_ULTRASONIC;
  constant TRIG_US : positive := 12;
  constant PING_MS : positive := 65;
  constant ECHO_LIMIT_US : positive := 26000;
  -- A completed, over-range pulse differs from an input stuck high.
  constant ECHO_STUCK_US : positive := 55000;
  constant ECHO_MIN_US : positive := 100;
  constant ECHO_WAIT_US : positive := 3000;
  constant GAP_MM : positive := 200;
  constant SENSOR_OFFSET_MM : integer := 0; -- add to raw range for bumper gap
  constant HARD_MM : positive := 95;
  constant HOLD_MM : positive := 155;
  constant RELEASE_MM : positive := 185;
  constant CAPTURE_MM : positive := 440;
  constant GAP_GAIN : natural := 3;
  constant BAD_PINGS : positive := 3;
  -- True = stop on sustained missing echo even on an empty track.
  constant STOP_ON_MISSING_ECHO : boolean := false;
  constant STRICT_ECHO : boolean := ULTRASONIC_ENABLED and STOP_ON_MISSING_ECHO;
  constant BAUD : positive := 9600;
  constant FRAME_MS : positive := 40;
  constant LINK_MS : positive := 220;
  constant START_ACK_MS : positive := 550;
  constant BEEP_MS : positive := 600;
  constant BEEP_HZ : natural := 2000; -- 0 for active low DC buzzer
  constant LED_ON : std_logic := '1';
  constant DIGIT_US : positive := 800;

  subtype speed_t is integer range -4095 to 4095;
  subtype duty_t is integer range -1000 to 1000;
  subtype count_t is integer range -2047 to 2047;
  subtype range_t is integer range 0 to 8191;
  subtype byte_t is std_logic_vector(7 downto 0);
  subtype lap_t is integer range 1 to 3;
  type state_t is (IDLE, GO, DONE, FAULT);
  type fault_t is (OK, USER_STOP, LOST_LINE, TOO_CLOSE, NO_ECHO,
                   LINK_LOST, PEER_STOP, STALL_L, STALL_R, NO_MARK,
                   OVERTIME, MERGE_RISK, WRONG_DIR, FORK_NOT_FOUND, BRANCH_NOT_CLEAR);
  function clip(x,lo,hi: integer) return integer;
  function bitval(b: boolean) return std_logic;
  function pulses(mm: natural) return natural;
  function inner_at(lap: lap_t; who: role_t) return boolean;
  function last_lap return lap_t;
end package;

package body config is
  function clip(x,lo,hi: integer) return integer is
  begin
    if x<lo then return lo; elsif x>hi then return hi; else return x; end if;
  end;
  function bitval(b: boolean) return std_logic is
  begin
    if b then return '1'; else return '0'; end if;
  end;
  function pulses(mm: natural) return natural is
  begin return (mm*COUNTS_M+500)/1000; end;
  function inner_at(lap: lap_t; who: role_t) return boolean is
  begin
    if PROFILE=PAIR_ONE then return ONE_PLAN(lap)='1';
    elsif PROFILE=PAIR_THREE then
      if who=LEADER then return LEAD_PLAN(lap)='1';
      else return FOLLOW_PLAN(lap)='1'; end if;
    else return SOLO_PLAN(lap)='1'; end if;
  end;
  function last_lap return lap_t is
  begin
    if PROFILE=PAIR_ONE then return 1;
    elsif PROFILE=PAIR_THREE then return TEAM_LAPS;
    else return SOLO_LAPS; end if;
  end;
end package body;

