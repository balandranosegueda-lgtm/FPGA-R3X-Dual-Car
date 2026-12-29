library ieee;
use ieee.std_logic_1164.all;
use work.config.all;

entity tb_solo_course is end;

architecture test of tb_solo_course is
  signal clk,rst,run,ms,step,valid,marker,mode_b,single_lap : std_logic := '0';
  signal done : boolean := false;
  signal bits : byte_t := x"FF";
  signal delta : count_t := 0;
  signal lap : lap_t;
  signal inner_section,locked,armed,finish : std_logic;
  signal fault : fault_t;
  signal normal_steer,steer,cap : speed_t;
  signal road : road_speed_t;
  signal pass_set : road_speed_t := PASS_DEFAULT;
  signal yield_set : road_speed_t := YIELD_DEFAULT;
  signal pos,b,d,a : natural range 0 to COURSE_COUNT_LIMIT;
begin
  clk<=not clk after 5 ns when not done else '0';
  tracker: entity work.line_follow generic map(FULL_BLACK_MARK=>true)
    port map(clk,rst,ms,valid,bits,'0','0',normal_steer,marker,open,open,open);
  dut: entity work.solo_course
    port map(clk,rst,run,ms,step,valid,marker,bits,mode_b,single_lap,delta,delta,
             normal_steer,lap,inner_section,locked,armed,finish,fault,steer,cap,pos,b,d,a,
             road,CRUISE,pass_set,yield_set);

  process
    procedure cycles(n:positive:=1) is
    begin for i in 1 to n loop wait until falling_edge(clk); end loop; end;
    procedure frame(pattern:byte_t; n:positive:=1) is
    begin bits<=pattern; valid<='1'; cycles(n); valid<='0'; cycles; end;
    procedure tick_ms(n:positive) is
    begin ms<='1'; cycles(n); ms<='0'; cycles; end;
    procedure move_to(goal:natural) is
      variable remaining : natural;
      variable chunk : count_t;
    begin
      assert goal>=pos severity failure;
      remaining:=goal-pos;
      while remaining>0 loop
        chunk:=clip(remaining,0,1000);
        delta<=chunk; step<='1'; cycles; remaining:=remaining-chunk;
      end loop;
      step<='0'; delta<=0; cycles(2);
    end;
    procedure start(select_b,one_lap:std_logic) is
    begin
      run<='0'; rst<='1'; cycles;
      mode_b<=select_b; single_lap<=one_lap;
      rst<='0'; run<='1'; cycles(2);
      frame(x"FF",MARK_FRAMES+3);
      assert lap=1 and finish='0' and armed='0' severity failure;
      frame(x"18");
      tick_ms(A_CLEAR_MS);
    end;
    procedure test_b(inner:std_logic) is
      variable chosen,wrong,near_center:byte_t;
      variable held:speed_t;
      variable approach_speed,lock_speed:positive;
    begin
      if lap=3 and inner='0' then
        approach_speed:=LAP3_OUTER_B_SPEED; lock_speed:=LAP3_OUTER_B_SPEED;
      elsif lap=2 then approach_speed:=LAP2_B_APPROACH_SPEED; lock_speed:=LAP2_B_LOCK_SPEED;
      else approach_speed:=B_SPEED; lock_speed:=B_SPEED; end if;
      if inner='1' then chosen:=x"02"; wrong:=x"40"; near_center:=x"0C";
      else chosen:=x"40"; wrong:=x"02"; near_center:=x"30"; end if;
      frame(x"42",B_CONFIRM_FRAMES+1);
      assert locked='0' report "Split outside B window armed the branch" severity failure;
      frame(x"18");
      move_to(B_OPEN_COUNTS+20);
      tick_ms(1);
      assert cap=CRUISE-COURSE_RAMP_MM_S_PER_MS severity failure;
      tick_ms(CRUISE);
      assert cap=approach_speed severity failure;
      frame(x"1C",B_CONFIRM_FRAMES);
      assert locked='0' severity failure;
      assert (inner='1' and steer<normal_steer) or (inner='0' and steer>normal_steer)
        report "Merged B bias went toward the wrong branch" severity failure;
      frame(x"42",1);
      frame(x"18");
      assert locked='0' report "One split frame committed a branch" severity failure;
      frame(x"42",B_CONFIRM_FRAMES);
      assert locked='1' and inner_section=inner and b=pos and fault=OK severity failure;
      tick_ms(CRUISE);
      assert cap=lock_speed and road=CRUISE report "Unexpected B lock speed" severity failure;
      assert (inner='1' and steer<0) or (inner='0' and steer>0) severity failure;
      held:=steer;
      frame(wrong);
      assert steer=held report "Wrong branch captured the lock" severity failure;
      frame(chosen);
      frame(near_center);
      frame(x"18",B_CLEAR_FRAMES+2);
      assert cap=lock_speed severity failure;
      move_to(b+B_EXIT_COUNTS);
      frame(x"18");
      tick_ms(CRUISE);
      assert steer=normal_steer severity failure;
      if lap=2 and inner='1' then
        assert cap=pass_set and road=pass_set severity failure;
      elsif lap=3 and inner='0' then
        assert cap=yield_set and road=yield_set severity failure;
      else assert cap=CRUISE and road=CRUISE severity failure;
      end if;
    end;
    procedure test_d(inner:std_logic; optical:boolean) is
      variable start_d,end_d:natural;
    begin
      if inner='1' then start_d:=D_IN_OPEN_FROM_B; end_d:=D_IN_CLOSE_FROM_B;
      else start_d:=D_OUT_OPEN_FROM_B; end_d:=D_OUT_CLOSE_FROM_B; end if;
      if optical then
        move_to(b+start_d+10);
        if inner='1' then frame(x"08"); else frame(x"10"); end if;
        frame(x"24",D_CONFIRM_FRAMES);
        tick_ms(200);
        if lap=2 and inner='1' then assert cap=pass_set and road=pass_set severity failure;
        elsif lap=3 and inner='0' then assert cap=yield_set and road=yield_set severity failure;
        else assert cap=CRUISE and road=CRUISE severity failure; end if;
        frame(x"18",D_CLEAR_FRAMES);
      else move_to(b+end_d+10);
      end if;
      assert inner_section='0' and d=pos and fault=OK severity failure;
      tick_ms(200);
      assert cap=CRUISE and road=CRUISE report "D release" severity failure;
    end;
    procedure test_a(inner:std_logic; is_last:boolean) is
      variable open_at,slow_at:natural;
      variable current_lap:lap_t;
    begin
      current_lap:=lap;
      if inner='1' then open_at:=A_IN_OPEN_COUNTS; slow_at:=A_IN_SLOW_COUNTS;
      else open_at:=A_OUT_OPEN_COUNTS; slow_at:=A_OUT_SLOW_COUNTS; end if;
      move_to(open_at-10);
      frame(x"FF",MARK_FRAMES+2);
      assert lap=current_lap and finish='0' and armed='0' severity failure;
      frame(x"18");
      tick_ms(A_CLEAR_MS);
      move_to(slow_at+1);
      tick_ms(CRUISE);
      assert armed='1' severity failure;
      if is_last then assert cap=A_FINISH_SPEED severity failure;
      else assert cap=CRUISE severity failure; end if;
      frame(x"FF",MARK_FRAMES-1);
      frame(x"7F");
      assert lap=current_lap and finish='0' severity failure;
      frame(x"FF",MARK_FRAMES+5);
      assert fault=OK and a=slow_at+1 severity failure;
      if is_last then
        assert finish='1' and lap=current_lap severity failure;
      else
        frame(x"FF",MARK_FRAMES+5);
        assert finish='0' and lap=current_lap+1 and pos=0 and armed='0' severity failure;
        frame(x"18");
        tick_ms(A_CLEAR_MS);
      end if;
    end;
  begin
    -- First measure from the rear grid, then from the first full A stripe.
    for offset in 1 to 3 loop
      run<='0'; rst<='1'; cycles;
      mode_b<='0'; single_lap<='0'; rst<='0'; run<='1'; cycles(2);
      frame(x"18"); move_to(offset*1000);
      frame(x"FF",MARK_FRAMES-1); frame(x"18");
      assert pos=offset*1000 and locked='0' severity failure;
      frame(x"FF",MARK_FRAMES+3);
      assert pos=0 and lap=1 and finish='0' and fault=OK and a=offset*1000
        report "First A did not set the route origin" severity failure;
      frame(x"18"); tick_ms(A_CLEAR_MS);
      move_to(1500); frame(x"14",B_CONFIRM_FRAMES);
      assert locked='1' and b=1500 and fault=OK and steer>0 severity failure;
    end loop;
    report "PASS rear grid, first A, measured B mask 20 at 1500" severity note;
    run<='0'; rst<='1'; cycles; rst<='0'; frame(x"FF",MARK_FRAMES+4);
    run<='1'; cycles(2); frame(x"18"); move_to(1500);
    frame(x"14",B_CONFIRM_FRAMES);
    assert locked='1' and b=1500 and fault=OK report "Start already on A" severity failure;
    run<='0'; rst<='1'; cycles; rst<='0'; run<='1'; cycles(2);
    frame(x"18"); move_to(1500); frame(x"14",B_CONFIRM_FRAMES);
    assert locked='0' and fault=OK severity failure;
    move_to(B_CLOSE_COUNTS+1); frame(x"18");
    assert fault=OK and locked='0' severity failure;
    run<='0'; cycles(3); run<='1'; cycles(2);
    frame(x"FF",MARK_FRAMES+1); frame(x"18"); tick_ms(A_CLEAR_MS);
    assert pos=0 and lap=1 and a=B_CLOSE_COUNTS+1 severity failure;
    test_b('0'); test_d('0',true); test_a('0',false);
    test_b('1'); test_d('1',true); test_a('1',false);
    test_b('0'); test_d('0',true); test_a('0',true);
    report "PASS rear start, pause, outer-inner-outer" severity note;
    run<='0'; rst<='1'; cycles; rst<='0'; run<='1'; cycles(2);
    frame(x"18"); move_to(START_A_SEARCH_COUNTS+1);
    assert fault=NO_MARK and finish='0' severity failure;
    report "PASS missing first A distinct from missing B" severity note;
    start('1','1');
    test_b('1'); test_d('1',true); test_a('1',true);
    report "PASS single inner and BFD lamp" severity note;
    start('0','1');
    test_b('0'); test_d('0',false); test_a('0',true);
    report "PASS single outer and A stop" severity note;
    start('0','0');
    mode_b<='1'; single_lap<='1';
    test_b('0'); test_d('0',true); test_a('0',false);
    test_b('1'); test_d('1',true); test_a('1',false);
    test_b('0'); test_d('0',true); test_a('0',true);
    report "PASS outer-inner-outer and switch latch" severity note;
    pass_set<=785; yield_set<=415;
    start('0','0');
    test_b('0'); test_d('0',true); test_a('0',false);
    test_b('1'); test_d('1',true); test_a('1',false);
    test_b('0'); test_d('0',false); test_a('0',true);
    report "PASS dynamic B-D ceilings, B lock and D timeout release" severity note;
    start('1','0');
    test_b('1'); test_d('1',true); test_a('1',false);
    test_b('0'); test_d('0',true); test_a('0',false);
    test_b('1'); test_d('1',true); test_a('1',true);
    report "PASS inner-outer-inner" severity note;
    start('1','1');
    move_to(B_CLOSE_COUNTS+1);
    assert fault=FORK_NOT_FOUND and finish='0' severity failure;
    start('1','1');
    move_to(B_OPEN_COUNTS);
    frame(x"42",B_CONFIRM_FRAMES);
    move_to(b+B_LOCK_MAX_COUNTS+1);
    assert fault=BRANCH_NOT_CLEAR and finish='0' severity failure;
    report "PASS tb_solo_course" severity note;
    done<=true;
    wait;
  end process;
end;
