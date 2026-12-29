library ieee;
use ieee.std_logic_1164.all;
use work.config.all;

entity tb_leader is end;
architecture test of tb_leader is
  signal clk,rst,run,ms,step,valid,marker,fresh : std_logic := '0';
  signal bits : byte_t := x"FF";
  signal delta : count_t := 0;
  signal lap : lap_t;
  signal inside,locked,armed,finish,early,following,held,failed : std_logic;
  signal fault : fault_t;
  signal tracking,steer,cap,pace_cmd : speed_t;
  signal road : road_speed_t;
  signal pos,b,d,a : natural range 0 to COURSE_COUNT_LIMIT;
  signal dist : range_t := 200;
  signal status : echo_status_t := ECHO_VALID;
  signal passing : road_speed_t := PASS_DEFAULT;
  signal yielding : road_speed_t := YIELD_DEFAULT;
  signal speed : open_speed_t := OPEN_SPEED_DEFAULT;
  signal completed : boolean := false;
begin
  clk<=not clk after 10 ns when not completed else '0';
  tracker: entity work.line_follow generic map(true)
    port map(clk,rst,ms,valid,bits,'0','0',tracking,marker,open,open,open);
  nav: entity work.solo_course
    port map(clk,rst,run,ms,step,valid,marker,bits,'0','0',delta,delta,
      tracking,lap,inside,locked,armed,finish,fault,steer,cap,pos,b,d,a,
      road,speed,passing,yielding,early,following);
  limiter: entity work.obstacle_limit
    port map(clk,rst,ms,run,fresh,status,dist,pace_cmd,held,failed,open,open,
      road,OBST_ACCEL_PER_MS,FOLLOW_SPEED_DEFAULT,FOLLOW_TREND_GAIN,early,following);
  process
    procedure cycles(n:positive:=1) is
    begin for i in 1 to n loop wait until falling_edge(clk); end loop; end;
    procedure frame(pattern:byte_t; n:positive:=1) is
    begin bits<=pattern; valid<='1'; cycles(n); valid<='0'; cycles; end;
    procedure ping(mm:natural; kind:echo_status_t:=ECHO_VALID) is
    begin dist<=mm; status<=kind; fresh<='1'; cycles; fresh<='0'; cycles(4); end;
    procedure ticks(n:positive) is
    begin
      for i in 1 to n loop
        if (i mod PING_MS)=1 then ping(200); end if;
        ms<='1'; cycles; ms<='0'; cycles;
      end loop;
      assert fault=OK and failed='0' report "unexpected fault" severity failure;
    end;
    procedure move_to(goal:natural) is
      variable chunk:natural;
    begin
      assert goal>=pos severity failure;
      while pos<goal loop
        chunk:=clip(goal-pos,0,1000);
        delta<=chunk; step<='1'; cycles;
      end loop;
      step<='0'; delta<=0; cycles(2);
    end;
    procedure stop_check is
    begin
      ping(150);
      assert held='1' and pace_cmd=0 report "150mm stop missed" severity failure;
      ping(200); ping(200);
      assert held='1' severity failure;
      ping(200); ticks(40);
      assert held='0' and pace_cmd>0 report "resume failed" severity failure;
    end;
    type three is array(1 to 3) of natural;
    constant approach:three:=(420,350,520);
    constant lock_speed:three:=(420,350,460);
    variable branch:three;
    variable expected:integer;
  begin
    assert ROLE=LEADER and PROFILE=SOLO and SOLO_MODE_A="001" and not FOLLOW_SYNC_START_A severity failure;
    for trial in 1 to 2 loop
      rst<='1'; run<='0'; cycles(3);
      if trial=1 then branch:=(850,450,900);
      else speed<=950; yielding<=500; passing<=1050; branch:=(950,500,1050); end if;
      rst<='0'; cycles(4); ping(200);
      if trial=1 then frame(x"FF",5); else frame(x"18",5); end if;
      run<='1'; cycles(3); frame(x"FF",5);
      assert lap=1 and pos=0 and armed='0' and following='0' and early='0' severity failure;
      assert pace_cmd=speed severity failure;
      stop_check;
      for i in 1 to 3 loop
        assert lap=i and finish='0' and armed='0' and pos=0 severity failure;
        assert following=bitval(i=3) report "follow across A" severity failure;
        frame(x"18",4); ticks(240);
        move_to(1000); ticks(200);
        assert cap=approach(i) report "B approach speed" severity failure;
        move_to(1500); frame(x"24",3);
        assert locked='1' and b=1500 and inside=bitval(i=3) severity failure;
        assert (i<3 and steer>0) or (i=3 and steer<0) report "B wrong side" severity failure;
        ticks(25);
        assert cap=lock_speed(i) and following=bitval(i=3) severity failure;
        move_to(2000); frame(x"18",18); ticks(200);
        assert following='0' and cap=branch(i) and road=branch(i) and pace_cmd=branch(i)
          report "wrong SW0/SW3/SW2 branch speed" severity failure;
        if i=3 then move_to(7500); else move_to(10000); end if;
        if trial=2 and i=2 then
          move_to(18000); -- D window timeout
        else
          frame(x"24",3);
          assert following='0' and road=branch(i) severity failure;
          frame(x"18",17);
          assert following='0' and road=branch(i) severity failure;
          frame(x"18",1);
        end if;
        assert d=pos and inside='0' and road=speed and following=bitval(i=2) severity failure;
        if i=2 then
          assert pace_cmd=yielding and held='0' report "zero or jump on D handoff" severity failure;
          ping(200); ticks(5);
          assert pace_cmd=yielding severity failure;
          ping(220); ticks(50);
          assert pace_cmd>yielding and pace_cmd<=800 report "no response to growing gap" severity failure;
          expected:=pace_cmd;
          ping(190); ticks(40);
          assert pace_cmd<expected report "no response to closing gap" severity failure;
          stop_check;
          for k in 1 to 3 loop ping(0,ECHO_MISSING); end loop;
          ms<='1'; cycles(40); ms<='0'; cycles;
          assert pace_cmd>120 severity failure;
        else
          assert pace_cmd=speed severity failure;
        end if;
        move_to(18100); frame(x"FF",5);
        assert armed='0' and finish='0' and lap=i severity failure;
        frame(x"18",4); ticks(220);
        move_to(21500); assert armed='1' severity failure;
        if i=3 then
          move_to(30500); ticks(200);
          assert cap=350 and following='0' severity failure;
        end if;
        frame(x"FF",5);
        assert finish=bitval(i=3) and fault=OK severity failure;
        report "PASS trial " & integer'image(trial) & " lap " & integer'image(i)
          & " branch " & integer'image(branch(i)) severity note;
      end loop;
    end loop;
    report "PASS tb_leader" severity note;
    completed<=true; wait;
  end process;
end;
