module clip_int (
  input logic signed [31:0] ax, ay, az, aw,
  input logic signed [31:0] ox, oy, oz, ow,
  input logic [5:0] acin, ocin,
  input logic clk,
  input logic rst,
  input logic start,
  
  output logic signed [31:0] px, py, pz, pw,
  output logic [5:0] pcout,
  output logic done
);
  //traw calcs

  div #(.WIDTH(32), .FBITS(16)) u_div (
    .clk   (clk),
    .rst   (rst),
    .start (start),
    .busy  (),      // unused
    .done  (done),
    .valid (),      // unused
    .dbz   (),      // unused
    .ovf   (),      // unused
    .a     (az),	
    .b     (az-oz), 
    .val   (t)
  );
  //traw in 32 bits
  logic signed [31:0] t;

  //px calcs
  logic signed [31:0] diffx;
  assign diffx = ox - ax;
  
  logic signed [31:0] multx;
  
  q16_mult u_x (.a(t), .b(diffx), .prod(multx));
  
  assign px = ax + multx;
  
  //py calcs
  logic signed [31:0] diffy;
  assign diffy = oy - ay;
  
  logic signed [31:0] multy;
  
  q16_mult u_y (.a(t), .b(diffy), .prod(multy));
  
  assign py = ay + multy;
  
  //pz calcs
  logic signed [31:0] diffz;
  assign diffz = oz - az;
  
  logic signed [31:0] multz;
  
  q16_mult u_z (.a(t), .b(diffz), .prod(multz));
  
  assign pz = az + multz;
  
  //pw calcs
  logic signed [31:0] diffw;
  assign diffw = ow - aw;
  
  logic signed [31:0] multw;
  
  q16_mult u_w (.a(t), .b(diffw), .prod(multw));
  
  assign pw = aw + multw;
  
  //pcout calcs, 5:4 is R. 3:2 is G. 1:0 is B.
  //rp
  logic [1:0] ra;
  assign ra = acin[5:4];
  
  logic [1:0] ro;
  assign ro = ocin[5:4];
  
  logic [1:0] rp;
  
  logic signed [2:0] diffr;
  assign diffr = ro - ra;  
  
  logic signed [31:0] multr;
  assign multr = t * diffr;
  
  logic signed [31:0] roundr;
  assign roundr = (multr + 2**15) >>> 16; 
  //shift right needs >>> because if mult by 2**-16 then would round integer to 0
  
  assign rp = ra + roundr;
  
  //gp
  logic [1:0] ga;
  assign ga = acin[3:2];
  
  logic [1:0] go;
  assign go = ocin[3:2];
  
  logic [1:0] gp;
  
  logic signed [2:0] diffg;
  assign diffg = go - ga;  
  
  logic signed [31:0] multg;
  assign multg = t * diffg;
  
  logic signed [31:0] roundg;
  assign roundg = (multg + 2**15) >>> 16;   
  
  assign gp = ga + roundg;
  
  //bp
  logic [1:0] ba;
  assign ba = acin[1:0];
  
  logic [1:0] bo;
  assign bo = ocin[1:0];
  
  logic [1:0] bp;
  
  logic signed [2:0] diffb;
  assign diffb = bo - ba;  
  
  logic signed [31:0] multb;
  assign multb = t * diffb;
  
  logic signed [31:0] roundb;
  assign roundb = (multb + 2**15) >>> 16; 
  
  assign bp = ba + roundb;
  
  //making pcout
  assign pcout = {rp, gp, bp};
  
endmodule