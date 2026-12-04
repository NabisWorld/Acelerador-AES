/* MiniSoC AES - Semana 7
 * Reset operacional: assercao assincrona, liberacao sincronizada.
 * RESET_RELEASE_CYCLES deve ser >= 2 (requisito de projeto).
 * pll_locked_i deve ser um sinal de lock confiavel, sem glitches.
 */
module minisoc_reset_ctrl #(
    parameter int RESET_RELEASE_CYCLES = 4
)(
    input  logic sys_clk_i,
    input  logic rst_n_i,
    input  logic pll_locked_i,
    output logic rst_sys_n_o,
    output logic sys_ready_o
);
    logic release_req_n;
    logic [RESET_RELEASE_CYCLES-1:0] release_sync_q;

    // Perda de lock ou reset global: nao depende de sys_clk.
    assign release_req_n = rst_n_i && pll_locked_i;

    // Todos os estagios iniciam em zero. Um bit 1 percorre
    // a cadeia a cada borda valida de sys_clk.
    always_ff @(posedge sys_clk_i or negedge release_req_n) begin
        if (!release_req_n)
            release_sync_q <= '0;
        else
            release_sync_q <= {release_sync_q[RESET_RELEASE_CYCLES-2:0], 1'b1};
    end

    assign rst_sys_n_o = release_sync_q[RESET_RELEASE_CYCLES-1];
    assign sys_ready_o = rst_sys_n_o;
endmodule
