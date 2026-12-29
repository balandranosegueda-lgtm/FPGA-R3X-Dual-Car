library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity sr04_core is
  port(clk,rst,us,echo: in std_logic; trig: out std_logic;
       mm: out range_t; good,fresh,bad: out std_logic; status: out echo_status_t);
end;
architecture rtl of sr04_core is
  type phase_t is (REST,PULSE,WAIT_RISE,HIGH_TIME);
  signal phase: phase_t := REST;
  signal period: natural range 0 to PING_MS*1000-1 := 0;
  signal timer: natural range 0 to PING_MS*1000 := 0;
  signal misses: natural range 0 to BAD_PINGS := 0;
  signal ok_last: std_logic := '0';
begin
  assert PING_MS*1000 > TRIG_US+ECHO_WAIT_US+ECHO_LIMIT_US severity failure;
  assert ECHO_STUCK_US>ECHO_LIMIT_US and
    PING_MS*1000>TRIG_US+ECHO_WAIT_US+ECHO_STUCK_US severity failure;
  trig<=bitval(phase=PULSE);
  good<=ok_last;
  bad<=bitval(misses=BAD_PINGS);
  process(clk)
    variable fail,missing,beyond: boolean;
  begin
    if rising_edge(clk) then
      fresh<='0'; fail:=false; missing:=false; beyond:=false;
      if rst='1' then
        phase<=REST; timer<=0; period<=0; ok_last<='0'; mm<=0; misses<=0; status<=ECHO_MISSING;
      elsif us='1' then
        if period=PING_MS*1000-1 then period<=0; else period<=period+1; end if;
        case phase is
          when REST =>
            if period=0 then
              if echo='0' then phase<=PULSE; timer<=0;
              else fail:=true; end if;
            end if;
          when PULSE =>
            if timer=TRIG_US-1 then phase<=WAIT_RISE; timer<=0;
            else timer<=timer+1; end if;
          when WAIT_RISE =>
            if echo='1' then phase<=HIGH_TIME; timer<=1;
            elsif timer>=ECHO_WAIT_US-1 then fail:=true; missing:=true;
            else timer<=timer+1; end if;
          when HIGH_TIME =>
            if timer>=ECHO_STUCK_US or (not SOLO_OBSTACLE and timer>=ECHO_LIMIT_US) then
              fail:=true;
            elsif echo='0' and timer>=ECHO_LIMIT_US then
              -- Solo only. Wait for the falling edge before classifying an
              -- over-range pulse. Never convert it to a distance of zero.
              fail:=true; beyond:=true;
            elsif echo='0' then
              if timer<ECHO_MIN_US then fail:=true;
              else
                mm<=clip((timer*351+1024)/2048+SENSOR_OFFSET_MM,0,range_t'high);
                status<=ECHO_VALID; misses<=0; ok_last<='1'; fresh<='1'; phase<=REST;
              end if;
            else timer<=timer+1; end if;
        end case;
        if fail then
          if beyond then status<=ECHO_BEYOND;
          elsif missing then status<=ECHO_MISSING; else status<=ECHO_INVALID; end if;
          mm<=0; ok_last<='0'; fresh<='1'; phase<=REST;
          if misses<BAD_PINGS then misses<=misses+1; end if;
        end if;
      end if;
    end if;
  end process;
end;
