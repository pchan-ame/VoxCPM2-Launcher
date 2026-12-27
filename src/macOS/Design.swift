import SwiftUI

let ink = Color(red:0.105,green:0.112,blue:0.205)
let muted = Color(red:0.395,green:0.416,blue:0.515)
let accent = Color(red:0.0,green:0.46,blue:0.43)
let line = Color(red:0.90,green:0.90,blue:0.946)
let iris = LinearGradient(colors:[Color(red:0.02,green:0.69,blue:0.58),Color(red:0.01,green:0.40,blue:0.46)],startPoint:.topLeading,endPoint:.bottomTrailing)
extension View {
    func panel() -> some View {
        self.background(.white,in:RoundedRectangle(cornerRadius:20))
            .overlay(RoundedRectangle(cornerRadius:20).stroke(Color.black.opacity(0.046)))
            .shadow(color:Color.indigo.opacity(0.043),radius:10,y:4)
    }
}
struct Press:ButtonStyle {
    var highlight = false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.64 : 1)
            .scaleEffect(configuration.isPressed && highlight ? 0.975 : 1)
    }
}
struct Mark:View {
    var body:some View {
        HStack(spacing:2.4) {
            ForEach([24,17,9,13,21,28],id:\.self) { height in
                Capsule().fill(.white).frame(width:3.2,height:CGFloat(height))
            }
        }.frame(width:46,height:46).background(iris,in:RoundedRectangle(cornerRadius:14))
            .shadow(color:accent.opacity(0.18),radius:6,y:3)
    }
}
struct Landscape:View {
    var voice:Int
    var body:some View {
        Canvas { ctx,size in
            let w=size.width,h=size.height
            let hue=[0.48,0.56,0.546,0.083,0.03,0.603,0.48,0.97,0.774][voice]
            let color=Color(hue:hue,saturation:0.59,brightness:0.94)
            ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(colors:[color.opacity(0.10),color.opacity(0.34)]),startPoint:.zero,endPoint:CGPoint(x:w,y:0)))
            let sun=CGPoint(x:w*0.77,y:h*0.35)
            ctx.fill(Path(ellipseIn:CGRect(x:sun.x-15,y:sun.y-15,width:30,height:30)),with:.color(Color(red:1,green:0.949,blue:0.827)))
            for i in 0..<3 {
                var path=Path(); path.move(to:CGPoint(x:w*0.29,y:h))
                for j in 0...140 {
                    let f=Double(j)/140
                    let x=w*(0.29+0.71*f)
                    let u=0.88-0.56*f+Double(i)*0.172
                    let a=0.095*sin(9*f+2*Double(i))+0.032*sin(19*f+Double(i))
                    path.addLine(to:CGPoint(x:x,y:h*(u+a)))
                }
                path.addLine(to:CGPoint(x:w,y:h));path.closeSubpath()
                ctx.fill(path,with:.linearGradient(Gradient(colors:[color.opacity(0),color.opacity(0.32+0.19*Double(i))]),startPoint:CGPoint(x:w*0.34,y:0),endPoint:CGPoint(x:w,y:0)))
            }
            for (x,y) in [(0.61,0.26),(0.65,0.21),(0.564,0.33)] {
                var bird=Path();bird.move(to:CGPoint(x:w*x-4,y:h*y));bird.addQuadCurve(to:CGPoint(x:w*x,y:h*y+2),control:CGPoint(x:w*x-1,y:h*y));bird.addQuadCurve(to:CGPoint(x:w*x+4,y:h*y-1),control:CGPoint(x:w*x+1,y:h*y-1));ctx.stroke(bird,with:.color(ink.opacity(0.44)),lineWidth:1)
            }
        }.clipShape(RoundedRectangle(cornerRadius:14))
    }
}
struct Wave:View {
    @ObservedObject var s:Studio
    var body:some View {
        GeometryReader { geo in
            Canvas { ctx,size in
                let n=max(1,Int(size.width/4));let dx=size.width/CGFloat(n)
                guard !s.peaks.isEmpty else {return}
                for i in 0..<n {
                    let start=i*s.peaks.count/n,end=max(start+1,(i+1)*s.peaks.count/n)
                    let peak=s.peaks[start..<end].max() ?? 0
                    let height=max(3,size.height*peak)
                    let rect=CGRect(x:CGFloat(i)*dx,y:(size.height-height)/2,width:2.6,height:height)
                    let played=Double(i)*s.duration<Double(n)*s.elapsed
                    ctx.fill(Path(roundedRect:rect,cornerRadius:1.3),with:.color(played ? accent : accent.opacity(0.27+0.36*peak)))
                }
            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged {s.seek($0.location.x/geo.size.width)})
        }.frame(height:44).help("点击或拖动波形定位")
    }
}
