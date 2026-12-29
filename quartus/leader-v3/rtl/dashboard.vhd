library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity dashboard is
  port(clk,rst,us,ms: in std_logic; value: in unsigned(15 downto 0);
       alarm: in std_logic; seg: out byte_t; sel: out std_logic_vector(5 downto 0);
       buzzer_n: out std_logic;
       lap_digit: in lap_t := 1; show_lap,dash_low: in std_logic := '0');
end;
architecture rtl of dashboard is
  type font_t is array(0 to 15) of byte_t;
  constant font: font_t := (x"3F",x"06",x"5B",x"4F",x"66",x"6D",x"7D",x"07",
                            x"7F",x"6F",others=>x"40");
  constant HALF: positive := CLK_HZ/(2*clip(BEEP_HZ,1,CLK_HZ/2));
  signal tone: std_logic := '0';
  signal time_on: natural range 0 to BEEP_MS := 0;
  signal div: natural range 0 to HALF-1 := 0;
  signal wait_us: natural range 0 to DIGIT_US-1 := 0;
  signal digit: natural range 0 to 5 := 5;
  signal next_lap,frame_lap: lap_t := 1;
  signal next_show,frame_show,next_dash,frame_dash,frame_ready: std_logic := '0';
  signal temp: unsigned(35 downto 0) := (others=>'0');
  signal bcd: unsigned(19 downto 0) := (others=>'0');
  signal bits_left: natural range 0 to 16 := 0;
begin
  buzzer_n<='0' when alarm='1' and time_on<BEEP_MS and (tone='1' or BEEP_HZ=0) else '1';
  process(clk)
    variable v: unsigned(35 downto 0);
    variable mask: std_logic_vector(5 downto 0);
  begin
    if rising_edge(clk) then
      if rst='1' or alarm='0' then time_on<=0; div<=0; tone<='0';
      else
        if ms='1' and time_on<BEEP_MS then time_on<=time_on+1; end if;
        if div=HALF-1 then tone<=not tone; div<=0; else div<=div+1; end if;
      end if;
      -- Capture all fields together during digit 5, then use the completed
      -- conversion for the entire next six-digit scan (including page changes).
      if rst='1' then bits_left<=0;
      elsif us='1' and digit=5 and wait_us=0 then
        temp<=resize(value,36); bits_left<=16;
        next_lap<=lap_digit; next_show<=show_lap; next_dash<=dash_low;
      elsif bits_left>0 then
        v:=temp;
        for i in 0 to 4 loop
          if v(19+4*i downto 16+4*i)>=5 then
            v(19+4*i downto 16+4*i):=v(19+4*i downto 16+4*i)+3;
          end if;
        end loop;
        temp<=shift_left(v,1); bits_left<=bits_left-1;
      end if;
      if rst='1' then
        sel<=(others=>'1'); seg<=x"00"; wait_us<=0; digit<=5; frame_ready<='0';
      elsif us='1' then
        if wait_us=DIGIT_US-1 then
          sel<=(others=>'1'); wait_us<=0;
          if digit=5 then
            digit<=0; bcd<=temp(35 downto 16); frame_lap<=next_lap;
            frame_show<=next_show; frame_dash<=next_dash; frame_ready<='1';
          else digit<=digit+1; end if;
        else
          wait_us<=wait_us+1;
          if wait_us=0 then
            if frame_ready='0' then seg<=x"00";
            elsif digit=5 then
              if frame_show='1' then seg<=font(frame_lap); else seg<=x"00"; end if;
            elsif frame_dash='1' then seg<=x"40";
            else seg<=font(to_integer(bcd(4*digit+3 downto 4*digit))); end if;
          elsif wait_us=1 then mask:=(others=>'1'); mask(digit):='0'; sel<=mask; end if;
        end if;
      end if;
    end if;
  end process;
end;
