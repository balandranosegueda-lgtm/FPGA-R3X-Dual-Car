library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config.all;

entity uart is
  port(clk,rst,rx: in std_logic; tx: out std_logic;
       send: in std_logic; data_in: in byte_t; busy: out std_logic;
       ready: out std_logic; data_out: out byte_t);
end;
architecture rtl of uart is
  constant T: positive := (CLK_HZ+BAUD/2)/BAUD;
  signal tc,rc: natural range 0 to T-1 := 0;
  signal ti,ri: natural range 0 to 10 := 0;
  signal tx_ready: std_logic;
  signal ts: std_logic_vector(9 downto 0) := (others=>'1');
  signal rs: byte_t := (others=>'0');
begin
  assert T>=8 severity failure;
  -- Accept a new byte at the exact end of the full stop bit. This keeps
  -- all ten bit periods, without inserting an extra idle clock.
  tx_ready<=bitval(ti=0 or (ti=1 and tc=0));
  tx<=ts(0); busy<=not tx_ready;
  process(clk) begin
    if rising_edge(clk) then
      ready<='0';
      if rst='1' then
        ts<=(others=>'1'); ti<=0; ri<=0; tc<=0; rc<=0; data_out<=x"00";
      else
        if tx_ready='1' and send='1' then
          ts<='1' & data_in & '0'; ti<=10; tc<=T-1;
        elsif ti/=0 then
          if tc=0 then ts<='1' & ts(9 downto 1); ti<=ti-1; tc<=T-1;
          else tc<=tc-1; end if;
        end if;
        if ri=0 then
          if rx='0' then ri<=1; rc<=T/2-1; end if;
        elsif rc>0 then rc<=rc-1;
        else
          rc<=T-1;
          case ri is
            when 1 =>
              if rx='0' then ri<=2; else ri<=0; end if;
            when 10 =>
              if rx='1' then ready<='1'; data_out<=rs; end if;
              ri<=0;
            when others => rs<=rx & rs(7 downto 1); ri<=ri+1;
          end case;
        end if;
      end if;
    end if;
  end process;
end;
