library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity radio is
  generic(IS_FOLLOWER: boolean := SLAVE_CAR);
  port(clk,rst,ms,rx: in std_logic; tx: out std_logic;
       state: in state_t; lap: in lap_t; clear_d: in std_logic;
       speed: in speed_t; mm: in range_t;
       live: out std_logic; peer: out state_t; peer_lap: out lap_t;
       peer_clear: out std_logic; peer_speed: out speed_t; peer_mm: out range_t);
end;
architecture rtl of radio is
  type frame_t is array(0 to 6) of byte_t;
  signal packet,received: frame_t := (others=>x"00");
  signal seq,old: unsigned(7 downto 0) := (others=>'0');
  signal push,busy,ready: std_logic := '0';
  signal txd,rxd,check_rx: byte_t := x"00";
  signal ri,ti: natural range 0 to 7 := 0;
  signal age: natural range 0 to LINK_MS := LINK_MS;
  signal period: natural range 0 to FRAME_MS-1 := 0;
  signal speed_code: natural range 0 to 255 := 0;
  signal valid: std_logic := '0';
  function octet(x: natural) return byte_t is
  begin return std_logic_vector(to_unsigned(x,8)); end;
begin
  assert FRAME_MS*BAUD>70000 severity failure;
  u: entity work.uart port map(clk,rst,rx,tx,push,txd,busy,ready,rxd);
  live<=valid;
  process(clk)
    variable f: frame_t;
    variable n: integer;
  begin
    if rising_edge(clk) then
      speed_code<=clip((speed*205)/1024,0,255);
      push<='0';
      if rst='1' then
        ti<=7; ri<=0; seq<=(others=>'0'); period<=0; age<=LINK_MS; valid<='0';
        peer<=IDLE; peer_lap<=1; peer_speed<=0; peer_clear<='0'; peer_mm<=0;
      else
        if ms='1' then
          if age<LINK_MS then
            age<=age+1;
            if age=LINK_MS-1 then valid<='0'; ri<=0; end if;
          end if;
          if period=FRAME_MS-1 then
            period<=0;
            if ti=7 then
              f(0):=x"A5"; f(1):=std_logic_vector(seq);
              f(2):=bitval(IS_FOLLOWER) & std_logic_vector(to_unsigned(profile_t'pos(PROFILE),2))
                & clear_d & std_logic_vector(to_unsigned(lap,2))
                & std_logic_vector(to_unsigned(state_t'pos(state),2));
              f(3):=octet(speed_code);
              f(4):=octet(mm mod 256); f(5):=octet(mm/256);
              f(6):=f(0) xor f(1) xor f(2) xor f(3) xor f(4) xor f(5);
              packet<=f; seq<=seq+1; ti<=0;
            end if;
          else period<=period+1; end if;
        end if;
        if ti<7 and busy='0' and push='0' then txd<=packet(ti); push<='1'; ti<=ti+1; end if;
        if ready='1' then
          if ri=0 then
            if rxd=x"A5" then ri<=1; check_rx<=rxd; end if;
          elsif ri<6 then
            received(ri)<=rxd; check_rx<=check_rx xor rxd; ri<=ri+1;
          else
            ri<=0;
            n:=to_integer(unsigned(received(2)(3 downto 2)));
            if rxd=check_rx and received(2)(7)/=bitval(IS_FOLLOWER)
              and unsigned(received(2)(6 downto 5))=profile_t'pos(PROFILE)
              and n/=0 and unsigned(received(5))<32
              and (valid='0' or old/=unsigned(received(1))) then
              valid<='1'; age<=0; old<=unsigned(received(1));
              peer<=state_t'val(to_integer(unsigned(received(2)(1 downto 0))));
              peer_lap<=n; peer_clear<=received(2)(4);
              peer_speed<=to_integer(unsigned(received(3)))*5;
              peer_mm<=to_integer(unsigned(received(5)))*256+to_integer(unsigned(received(4)));
            end if;
          end if;
        end if;
      end if;
    end if;
  end process;
end;
