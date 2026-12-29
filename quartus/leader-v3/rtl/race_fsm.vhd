library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity race_fsm is
  port(clk,rst,ms,press,visible,lost,good,bad,hard_stop: in std_logic;
       finish,missed,guard,live: in std_logic;
       peer: in state_t; lap,peer_lap: in lap_t; peer_clear: in std_logic;
       target_l,target_r,vel_l,vel_r: in speed_t;
       state: out state_t; reason: out fault_t; run: out std_logic;
       diagnostic: in std_logic := '0';
       course_fault: in fault_t := OK;
       obstacle_wait,ranging_fault: in std_logic := '0';
       motion_permit: in std_logic := '1'; bt_start: in std_logic := '0');
end;
architecture rtl of race_fsm is
  signal s: state_t := IDLE;
  signal armed,acked: std_logic := '0';
  signal start_pending: std_logic := '0';
  signal start_timer: natural range 0 to RACE_START_DELAY_MS := 0;
  signal elapsed: natural range 0 to RUN_LIMIT_MS := 0;
  signal sl,sr: natural range 0 to STALL_MS := 0;
  signal moving: std_logic;
begin
  state<=s;
  moving<=bitval(s=GO and (not PAIRED or SLAVE_CAR or acked='1'));
  run<=moving and motion_permit;
  process(clk)
    variable problem: fault_t;
    variable ready,split: boolean;
  begin
    if rising_edge(clk) then
      ready:=ranging_fault='0' and visible='1' and lost='0' and hard_stop='0' and (good='1' or not STRICT_ECHO);
      split:=PAIRED and inner_at(lap,LEADER)/=inner_at(lap,FOLLOWER);
      if rst='1' then
        s<=IDLE; reason<=OK; armed<='0'; acked<='0'; start_pending<='0';
        start_timer<=0; elapsed<=0; sl<=0; sr<=0;
      elsif s=IDLE then
        if live='0' then armed<='0';
        elsif peer=IDLE then armed<='1'; end if;
        if diagnostic='1' then
          start_pending<='0'; start_timer<=0;
        elsif bt_start='1' and ready and motion_permit='1' then
          s<=GO; reason<=OK; start_pending<='0'; start_timer<=0;
        elsif start_pending='1' then
          if press='1' or not ready or motion_permit='0' then
            start_pending<='0'; start_timer<=0;
          elsif ms='1' then
            if start_timer=RACE_START_DELAY_MS-1 then
              s<=GO; reason<=OK; start_pending<='0'; start_timer<=0;
            else start_timer<=start_timer+1; end if;
          end if;
        elsif SLAVE_CAR then
          if live='1' and armed='1' and peer=GO then
            if ready then s<=GO;
            else s<=FAULT;
              if lost='1' or visible='0' then reason<=LOST_LINE;
              elsif hard_stop='1' then reason<=TOO_CLOSE; else reason<=NO_ECHO; end if;
            end if;
          end if;
        elsif press='1' then
          if PAIRED and (live='0' or peer/=IDLE) then reason<=LINK_LOST;
          elsif visible='0' or lost='1' then reason<=LOST_LINE;
          elsif hard_stop='1' then reason<=TOO_CLOSE;
          elsif not ready then reason<=NO_ECHO;
          else start_pending<='1'; start_timer<=0; reason<=OK; end if;
        end if;
      elsif s=GO and motion_permit='0' then
        if press='1' or diagnostic='1' then s<=FAULT; reason<=USER_STOP; end if;
      elsif s=GO then
        -- Keep GO and the route alive. Do not count intentional waiting as driving.
        if obstacle_wait='1' then sl<=0; sr<=0;
        elsif ms='1' then
          if elapsed<RUN_LIMIT_MS then elapsed<=elapsed+1; end if;
          if target_l<=0 or vel_l>0 then sl<=0; elsif sl<STALL_MS then sl<=sl+1; end if;
          if target_r<=0 or vel_r>0 then sr<=0; elsif sr<STALL_MS then sr<=sr+1; end if;
        end if;
        if live='1' and peer=GO then acked<='1'; end if;
        problem:=OK;
        if diagnostic='1' or (press='1' and not SLAVE_CAR) then problem:=USER_STOP;
        elsif hard_stop='1' then problem:=TOO_CLOSE;
        elsif lost='1' then problem:=LOST_LINE;
        elsif course_fault/=OK then problem:=course_fault;
        elsif ranging_fault='1' or (STRICT_ECHO and bad='1') then problem:=NO_ECHO;
        elsif PAIRED and live='0' then problem:=LINK_LOST;
        elsif PAIRED and (peer=FAULT or (peer=IDLE and (SLAVE_CAR or acked='1'))
          or (peer=DONE and not SLAVE_CAR)) then problem:=PEER_STOP;
        elsif PAIRED and moving='0' and elapsed>=START_ACK_MS then problem:=LINK_LOST;
        elsif missed='1' then problem:=NO_MARK;
        elsif obstacle_wait='0' and elapsed=RUN_LIMIT_MS then problem:=OVERTIME;
        elsif obstacle_wait='0' and sl=STALL_MS then problem:=STALL_L;
        elsif obstacle_wait='0' and sr=STALL_MS then problem:=STALL_R;
        elsif peer=GO and split and not inner_at(lap,ROLE) and guard='1'
          and (peer_lap<lap or (peer_lap=lap and peer_clear='0')) then problem:=MERGE_RISK;
        elsif obstacle_wait='0' and ((target_l>0 and vel_l < -WRONG_WAY_MM_S)
          or (target_r>0 and vel_r < -WRONG_WAY_MM_S)) then
          problem:=WRONG_DIR;
        end if;
        if problem/=OK then s<=FAULT; reason<=problem;
        elsif (SLAVE_CAR and peer=DONE) or (not SLAVE_CAR and finish='1') then
          s<=DONE;
        end if;
      end if;
    end if;
  end process;
end;


