library ieee;
use ieee.std_logic_1164.all;
use work.config.all;

-- One contiguous burst per transition. Temporary obstacle waits leave the
-- race active. A stop supersedes pending starts at the next byte boundary.
entity bt_leader_tx is
  port(clk,reset_race,run,drive : in std_logic;
       tx,activity : out std_logic);
end;

architecture rtl of bt_leader_tx is
  signal active : std_logic := '0';
  signal desired,send,busy : std_logic;
  signal remaining : natural range 0 to BT_BURST_BYTES := 0;
  signal data : byte_t;
begin
  -- Keep the serializer and burst count alive across a race reset.
  serial: entity work.uart
    port map(clk=>clk,rst=>'0',rx=>'1',tx=>tx,send=>send,data_in=>data,
             busy=>busy,ready=>open,data_out=>open);
  desired<=run and not reset_race and (active or drive);
  data<=BT_GO_BYTE when desired='1' else BT_STOP_BYTE;
  send<=bitval(busy='0' and (desired/=active or remaining>0));
  activity<=send;
  process(clk) begin
    if rising_edge(clk) then
      active<=desired;
      if desired/=active then
        if send='1' then remaining<=BT_BURST_BYTES-1;
        else remaining<=BT_BURST_BYTES; end if;
      elsif send='1' then
        remaining<=remaining-1;
      end if;
    end if;
  end process;
end;
