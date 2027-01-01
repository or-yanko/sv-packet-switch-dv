        await FallingEdge(
            dut.clk
        )  # wait clock goes down (make sure clk state is down in the beggining of each test cycle)

        # ==== inject input ====
