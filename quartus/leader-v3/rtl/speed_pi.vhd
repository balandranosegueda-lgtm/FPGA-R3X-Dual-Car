library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity speed_pi is
  generic(FF_BASE_G: natural := FF_BASE; FF_GAIN_G: natural := FF_GAIN);
  port(clk,rst,update,en: in std_logic; delta: in count_t;
       target: in speed_t; measured: out speed_t; duty: out duty_t);
end;
architecture rtl of speed_pi is
  constant SCALE : positive := (1000000*256+COUNTS_M*WINDOW_MS/2)/(COUNTS_M*WINDOW_MS);
  signal vel: speed_t := 0;
  signal integ: integer range -I_LIMIT*256 to I_LIMIT*256 := 0;
  -- Register P and feedforward before the anti-windup stage.
  signal pending: std_logic := '0';
  signal pending2: std_logic := '0';
  signal error_reg: integer range -8190 to 8190 := 0;
  signal base_reg: integer range -16777216 to 16777215 := 0;
  signal u_reg: integer range -16777216 to 16777215 := 0;
  signal result: duty_t := 0;
begin
  measured<=vel;
  duty<=result when en='1' and target>0 else 0;
  process(clk)
    variable candidate,u: integer;
  begin
    if rising_edge(clk) then
      vel<=clip((delta*SCALE)/256,speed_t'low,speed_t'high);
      pending<=update;
      pending2<=pending;
      error_reg<=target-vel;
      base_reg<=FF_BASE_G*256+target*FF_GAIN_G+KP*(target-vel);
      if rst='1' or en='0' or target<=0 then
        integ<=0; result<=0; pending<='0'; pending2<='0';
      elsif pending='1' then
        candidate:=clip(integ+KI*error_reg,-I_LIMIT*256,I_LIMIT*256);
        u:=base_reg+candidate;
        if (u>MAX_DUTY*256 and error_reg>0) or (u<0 and error_reg<0) then
          u_reg<=base_reg+integ;
        else integ<=candidate; end if;
        if not ((u>MAX_DUTY*256 and error_reg>0) or (u<0 and error_reg<0)) then
          u_reg<=u;
        end if;
      end if;
      if rst='1' or en='0' or target<=0 then
        null;
      elsif pending2='1' then
        result<=clip(u_reg/256,0,MAX_DUTY);
      end if;
    end if;
  end process;
end;
