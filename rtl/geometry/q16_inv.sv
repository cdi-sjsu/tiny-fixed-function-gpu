module q16_inv (
  
  //input is w. output is 1/w
  input logic clk,
  input logic rst,
  input logic start,
  
  input logic signed [31:0] w,
  
  output logic [31:0] inv_w,
  output logic done
);
  
  div #(.WIDTH(32), .FBITS(16)) u_div (
    .clk   (clk),
    .rst   (rst),
    .start (start),
    .busy  (),      // unused
    .done  (done),
    .valid (),      // unused
    .dbz   (),      // unused
    .ovf   (),      // unused
    .a     (32'h0001_0000),  // 1.0 in Q16.16
    .b     (w),
    .val   (inv_w)
  );
  
endmodule