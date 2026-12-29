library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity motor_pwm is
  generic(INVERT: boolean := false);
  port(clk,rst,ms,en: in std_logic; cmd: in duty_t; pwm,in1,in2: out std_logic);
end;
architecture rtl of motor_pwm is
  constant PERIOD: positive := CLK_HZ/PWM_HZ;
  -- Precompute a Q12 scale, no divider in the switching path.
  constant GAIN: positive := (PERIOD*4096+500)/1000;
  signal saved: duty_t := 0;
  signal magnitude: natural range 0 to 1000 := 0;
  signal phase,width: natural range 0 to PERIOD := 0;
  signal dead: natural range 0 to REVERSE_MS := 0;
  signal reverse,active: std_logic := '0';
  signal on_now: std_logic;
begin
  on_now<=active and en and not rst;
  in1<=on_now and not (reverse xor bitval(INVERT));
  in2<=on_now and (reverse xor bitval(INVERT));
  pwm<=on_now when phase<width else '0';
  process(clk)
  begin
    if rising_edge(clk) then
      saved<=cmd;
      magnitude<=abs(cmd);
      if phase=PERIOD-1 then phase<=0; else phase<=phase+1; end if;
      if rst='1' then phase<=0; width<=0; active<='0'; dead<=0;
      else
        if ms='1' and dead/=0 then dead<=dead-1; end if;
        if en='0' or cmd=0 or (active='1' and reverse/=bitval(cmd<0)) then
          if active='1' then dead<=REVERSE_MS; end if;
          active<='0'; width<=0;
        elsif dead=0 and phase=PERIOD-1 and saved=cmd then
          if magnitude=1000 then width<=PERIOD;
          else width<=(magnitude*GAIN)/4096; end if;
          active<='1'; reverse<=bitval(cmd<0);
        end if;
      end if;
    end if;
  end process;
end;
