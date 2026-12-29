library ieee;
use ieee.std_logic_1164.all;
use work.config.all;

entity tb_obstacle is end;
architecture test of tb_obstacle is
  signal clk,rst,ms,press,fresh,run,hard,held,failed,valid: std_logic:='0';
  signal status: echo_status_t:=ECHO_MISSING;
  signal raw,distance: range_t:=0;
  signal speed: speed_t;
  signal state: state_t;
  signal reason: fault_t;
  signal permit,bt_start: std_logic:='0';
  signal velocity: speed_t:=200;
  signal setting: road_speed_t:=CRUISE;
  signal accel: follow_accel_t:=OBST_ACCEL_PER_MS;
begin
  clk<=not clk after 5 ns;
  p: entity work.pace port map(clk,rst,run,'0',fresh,raw,1,'0','0',0,speed,hard,
                                ms,status,held,failed,valid,distance,setting,accel);
  -- Deliberately leave targets nonzero during waiting to test stall masking.
  f: entity work.race_fsm port map(clk,rst,ms,press,'1','0','0','0',hard,
       '0','0','0','0',IDLE,1,1,'0',200,200,velocity,velocity,state,reason,run,
       '0',OK,held,failed,permit,bt_start);
  process
    procedure tick is begin wait until falling_edge(clk); end;
    procedure sample_range(kind:echo_status_t; d:natural:=0) is
    begin
      raw<=d; status<=kind; fresh<='1'; tick; fresh<='0'; tick; tick;
    end;
    procedure advance(n:natural) is
    begin
      ms<='1'; for i in 1 to n loop tick; end loop; ms<='0'; tick;
    end;
    procedure launch is
    begin
      rst<='1'; tick; rst<='0'; velocity<=200; permit<='1'; tick;
      sample_range(ECHO_VALID,200);
      assert run='0' and speed=0 severity failure;
      bt_start<='1'; tick; bt_start<='0'; tick;
      advance(50);
      assert state=GO and speed>0 and speed<=CRUISE severity failure;
    end;
    procedure ping(d:natural) is
    begin
      sample_range(ECHO_VALID,d); advance(PING_MS);
      assert speed>=0 and speed<=CRUISE and state=GO severity failure;
    end;
    variable old_speed: integer;
    variable gap,v,head: real;
  begin
    launch;
    old_speed:=speed; ping(225);
    assert speed>old_speed report "no acceleration" severity failure;
    old_speed:=speed; ping(200); ping(200);
    assert speed=old_speed report "speed not held" severity failure;
    ping(1500);
    assert speed=old_speed and distance=200 report "far outlier" severity failure;
    ping(200); ping(190);
    assert speed<old_speed and speed>0 report "no braking" severity failure;
    permit<='0'; tick; tick;
    assert speed=0 and run='0' severity failure;
    for i in 1 to 9 loop ping(230); end loop;
    assert speed=0 and state=GO severity failure;
    permit<='1'; tick; ping(230);
    assert speed>0 severity failure;
    sample_range(ECHO_VALID,150); velocity<=0;
    assert speed=0 and held='1' severity failure;
    for i in 1 to 12 loop ping(185); end loop;
    ping(210); ping(210);
    assert held='1' and speed=0 severity failure;
    velocity<=200; ping(210);
    assert speed>0 severity failure;
    sample_range(ECHO_VALID,130);
    for i in 1 to 2 loop sample_range(ECHO_MISSING); advance(65); end loop;
    assert speed=0 and valid='0' severity failure;
    for i in 1 to 5 loop sample_range(ECHO_MISSING); advance(65); end loop;
    assert speed=CRUISE and valid='0' severity failure;
    ping(240);
    assert speed=CRUISE report "reacquisition stop" severity failure;
    for i in 1 to 3 loop sample_range(ECHO_INVALID); end loop;
    assert speed=0 and state=FAULT and reason=NO_ECHO severity failure;
    launch; advance(OBST_STALE_MS);
    assert state=FAULT and reason=NO_ECHO and speed=0 severity failure;
    for i in 0 to 4 loop
      case i is
        when 0 => setting<=OPEN_SPEED_MIN;
        when 1 => setting<=OPEN_SPEED_DEFAULT;
        when 2 => setting<=OPEN_SPEED_MAX;
        when 3 => setting<=PASS_DEFAULT;
        when others => setting<=YIELD_DEFAULT;
      end case;
      launch;
      old_speed:=speed;
      for j in 1 to OBST_RESUME_FRAMES-1 loop
        sample_range(ECHO_MISSING); advance(PING_MS);
        assert speed=old_speed report "early open-road boost" severity failure;
      end loop;
      sample_range(ECHO_BEYOND); advance(1);
      assert speed=old_speed+OPEN_ACCEL_PER_MS severity failure;
      for j in 1 to 3 loop sample_range(ECHO_MISSING); advance(PING_MS); end loop;
      assert speed=setting report "open road limit ignored" severity failure;
      ping(200);
      assert speed=clip(setting,0,CRUISE) report "reacquisition limit" severity failure;
      sample_range(ECHO_VALID,150); assert speed=0 and held='1' severity failure;
    end loop;
    setting<=CRUISE;
    for i in follow_accel_t loop
      accel<=i;
      launch; advance(80);
      assert speed=FOLLOW_START_SPEED severity failure;
      sample_range(ECHO_VALID,250); advance(1);
      assert speed=FOLLOW_START_SPEED+i severity failure;
      advance(PING_MS);
      assert speed=FOLLOW_START_SPEED+i*PING_MS severity failure;
      sample_range(ECHO_VALID,145); assert speed=0 and held='1' severity failure;
    end loop;
    accel<=OBST_ACCEL_PER_MS;
    report "PASS all six follow acceleration levels" severity note;
    report "PASS configurable open road boost and reacquisition" severity note;
    -- Illustrative plant only: 45 ms lag, no slip and ideal sonar.
    launch; gap:=200.0; v:=0.0;
    for i in 1 to 135 loop
      if i<=45 then head:=450.0;
      elsif i<=90 then head:=300.0;
      else head:=500.0; end if;
      sample_range(ECHO_VALID,integer(gap));
      for k in 1 to PING_MS loop
        advance(1);
        v:=v+(real(speed)-v)/45.0;
        gap:=gap+(head-v)/1000.0;
      end loop;
      assert gap>150.0 and state=GO severity failure;
      if i mod 45=0 then
        report "model leader=" & integer'image(integer(head)) & " gap=" & integer'image(integer(gap));
        assert abs(gap-200.0)<12.0 severity failure;
      end if;
    end loop;
    report "PASS tb_obstacle" severity note; wait;
  end process;
end;
