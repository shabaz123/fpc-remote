// Compiled at runtime by Windows PowerShell's built-in .NET Framework compiler.
// One instrument, one isolated Ethernet link. No router/DNS options.
using System;
using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class FpcDhcpServer {
    static readonly IPAddress Server = IPAddress.Parse("192.168.50.1");
    static readonly byte[] Lease = {192,168,50,2};
    static readonly byte[] Mask = {255,255,255,0};
    static string clientMac;

    static bool Ethernet(NetworkInterface n) {
        int t = (int)n.NetworkInterfaceType;
        return t == 6 || t == 62 || t == 69 || t == 117;
    }
    static int Validate(string adapterId, out bool ready) {
        ready = false;
        NetworkInterface selected = null;
        foreach (NetworkInterface n in NetworkInterface.GetAllNetworkInterfaces()) {
            if (String.Equals(n.Id, adapterId, StringComparison.OrdinalIgnoreCase)) selected = n;
            else if (n.OperationalStatus == OperationalStatus.Up) {
                foreach (UnicastIPAddressInformation a in n.GetIPProperties().UnicastAddresses) {
                    byte[] b = a.Address.GetAddressBytes();
                    if (b.Length == 4 && b[0] == 192 && b[1] == 168 && b[2] == 50)
                        throw new InvalidOperationException("Another active adapter uses 192.168.50.0/24.");
                }
            }
        }
        if (selected == null || !Ethernet(selected))
            throw new InvalidOperationException("Selected Ethernet adapter is missing or is not Ethernet.");
        IPInterfaceProperties p = selected.GetIPProperties();
        int ipv4 = 0;
        bool exact = false;
        foreach (UnicastIPAddressInformation a in p.UnicastAddresses) {
            if (a.Address.AddressFamily != AddressFamily.InterNetwork) continue;
            ipv4++;
            if (a.Address.Equals(Server) && new IPAddress(Mask).Equals(a.IPv4Mask)) exact = true;
        }
        foreach (GatewayIPAddressInformation g in p.GatewayAddresses)
            if (g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any))
                throw new InvalidOperationException("Dedicated adapter must not have an IPv4 default gateway.");
        if (p.GetIPv4Properties().IsDhcpEnabled || ipv4 > 1 || (ipv4 == 1 && !exact))
            throw new InvalidOperationException("Set the dedicated adapter to static 192.168.50.1 / 255.255.255.0, without a gateway.");
        // Windows may temporarily report link-down or no IPv4 addresses
        // during Ethernet negotiation. No traffic may be sent until ready.
        ready = selected.OperationalStatus == OperationalStatus.Up && exact && ipv4 == 1;
        return p.GetIPv4Properties().Index;
    }

    static bool Same(byte[] a, byte[] b) {
        if (a == null || b == null || a.Length != b.Length) return false;
        for (int i=0;i<a.Length;i++) if (a[i]!=b[i]) return false;
        return true;
    }
    static byte[] Part(byte[] p, int offset, int count) {
        byte[] b = new byte[count]; Array.Copy(p,offset,b,0,count); return b;
    }
    static void Opt(List<byte> p, byte type, params byte[] bytes) {
        p.Add(type); p.Add((byte)bytes.Length); p.AddRange(bytes);
    }
    // Pure packet handler; null means silently ignore. Relay agents and other
    // DHCP servers are deliberately unsupported. Single MAC for this session.
    public static byte[] Reply(byte[] p, int length) {
        if (length < 240 || length > p.Length || p[0]!=1 || p[1]!=1 || p[2]!=6 || p[3]!=0 ||
            !Same(Part(p,24,4),new byte[4]) || !Same(Part(p,236,4),new byte[]{99,130,83,99})) return null;
        Dictionary<int,byte[]> opts = new Dictionary<int,byte[]>();
        bool end = false;
        for (int pos=240;pos<length;) {
            int type=p[pos++]; if(type==0) continue; if(type==255) { end=true; break; }
            if(pos>=length) return null;
            int size=p[pos++]; if(pos+size>length) return null;
            if (opts.ContainsKey(type)) return null;
            opts[type]=Part(p,pos,size); pos+=size;
        }
        byte[] message;
        if (!end || !opts.TryGetValue(53,out message) || message.Length!=1) return null;
        byte kind=message[0];
        if(kind!=1 && kind!=3 && kind!=7) return null;
        byte[] id;
        if(opts.TryGetValue(54,out id) && !Same(id,Server.GetAddressBytes())) return null;
        string mac=BitConverter.ToString(p,28,6);
        if(mac=="00-00-00-00-00-00" || (p[28]&1)!=0 || (clientMac!=null && mac!=clientMac)) return null;
        if(kind==7) { if(mac==clientMac) clientMac=null; return null; }
        byte response=2;
        if(kind==3) {
            byte[] requested;
            if(!opts.TryGetValue(50,out requested)) requested=Part(p,12,4);
            if(requested.Length!=4) return null;
            response=(byte)(Same(requested,Lease)?5:6);
        }
        if(response!=6) clientMac=mac;
        byte[] header=new byte[240];
        header[0]=2; header[1]=1; header[2]=6;
        Array.Copy(p,4,header,4,4); // transaction ID
        header[10]=p[10]; header[11]=p[11]; // preserve client flags
        Array.Copy(p,28,header,28,16);
        if(response!=6) Array.Copy(Lease,0,header,16,4);
        // siaddr is not a DHCP server identifier; no boot server here.
        Array.Copy(new byte[]{99,130,83,99},0,header,236,4);
        List<byte> result=new List<byte>(header);
        Opt(result,53,response); Opt(result,54,Server.GetAddressBytes());
        if(response!=6) {
            Opt(result,51,0,0,14,16); // 3600 seconds
            Opt(result,1,Mask);
            Opt(result,58,0,0,7,8); // T1=1800
            Opt(result,59,0,0,12,78); // T2=3150
            Opt(result,28,192,168,50,255);
        }
        result.Add(255); while(result.Count<300) result.Add(0);
        return result.ToArray();
    }

    // Windows WSASendMsg + IP_PKTINFO pins both source address and outgoing
    // interface. Do not use a normal wildcard UDP broadcast on a multi-NIC PC.
    [StructLayout(LayoutKind.Sequential)] struct Buf { public uint len; public IntPtr buf; }
    [StructLayout(LayoutKind.Sequential)] struct Msg {
        public IntPtr name; public int namelen; public IntPtr buffers;
        public uint count; public Buf control; public uint flags;
    }
    [StructLayout(LayoutKind.Sequential)] struct Cmsg { public UIntPtr len; public int level; public int type; }
    [DllImport("Ws2_32.dll", SetLastError=true)] static extern int WSASendMsg(IntPtr s, ref Msg msg, uint flags, out uint sent, IntPtr overlapped, IntPtr completion);
    [DllImport("Ws2_32.dll")] static extern int WSAGetLastError();
    static void Send(Socket s, byte[] data, int index, bool renewal) {
        IntPtr payload=IntPtr.Zero, buffer=IntPtr.Zero, address=IntPtr.Zero, control=IntPtr.Zero;
        try {
            payload=Marshal.AllocHGlobal(data.Length); Marshal.Copy(data,0,payload,data.Length);
            buffer=Marshal.AllocHGlobal(Marshal.SizeOf(typeof(Buf)));
            Marshal.StructureToPtr(new Buf {len=(uint)data.Length,buf=payload},buffer,false);
            // sockaddr_in: AF_INET, UDP 68, limited broadcast, zero padding.
            byte[] dest={2,0,0,68,255,255,255,255,0,0,0,0,0,0,0,0};
            if (renewal) Array.Copy(Lease,0,dest,4,4);
            address=Marshal.AllocHGlobal(dest.Length); Marshal.Copy(dest,0,address,dest.Length);
            int h=Marshal.SizeOf(typeof(Cmsg));
            int aligned=(h+IntPtr.Size-1)&~(IntPtr.Size-1);
            int used=aligned+8, space=(used+IntPtr.Size-1)&~(IntPtr.Size-1);
            control=Marshal.AllocHGlobal(space); Marshal.Copy(new byte[space],0,control,space);
            Marshal.StructureToPtr(new Cmsg {len=new UIntPtr((uint)used),level=0,type=19},control,false); // IP_PKTINFO
            Marshal.Copy(Server.GetAddressBytes(),0,IntPtr.Add(control,aligned),4);
            Marshal.WriteInt32(control,aligned+4,index);
            Msg msg=new Msg {name=address,namelen=dest.Length,buffers=buffer,count=1,control=new Buf {len=(uint)space,buf=control},flags=0};
            uint sent;
            if(WSASendMsg(s.Handle,ref msg,0,out sent,IntPtr.Zero,IntPtr.Zero)!=0)
                throw new SocketException(WSAGetLastError());
            if(sent!=data.Length) throw new InvalidOperationException("Short DHCP datagram send.");
        } finally {
            foreach(IntPtr p in new[]{payload,buffer,address,control}) if(p!=IntPtr.Zero) Marshal.FreeHGlobal(p);
        }
    }
    public static void Run(string id, int parentPid) {
        bool linkReady;
        int index=Validate(id,out linkReady);
        using(Process parent=Process.GetProcessById(parentPid))
        using(Socket s=new Socket(AddressFamily.InterNetwork,SocketType.Dgram,ProtocolType.Udp)) {
            s.ExclusiveAddressUse=true;
            s.SetSocketOption(SocketOptionLevel.IP,SocketOptionName.PacketInformation,true);
            s.EnableBroadcast=true; s.ReceiveTimeout=1000;
            s.Bind(new IPEndPoint(IPAddress.Any,67));
            Console.WriteLine("READY"); Console.Out.Flush();
            byte[] buf=new byte[2048];
            Stopwatch clock=Stopwatch.StartNew();
            long pendingSince=-1;
            while(!parent.HasExited) {
                if(Validate(id,out linkReady)!=index) throw new InvalidOperationException("Adapter configuration changed.");
                if(!linkReady) {
                    if(pendingSince<0) {
                        pendingSince=clock.ElapsedMilliseconds;
                        Console.WriteLine("LINK_WAIT"); Console.Out.Flush();
                    }
                    if(clock.ElapsedMilliseconds-pendingSince>=60000)
                        throw new InvalidOperationException("Dedicated Ethernet link or static IPv4 address did not become ready within 60 seconds.");
                    System.Threading.Thread.Sleep(250);
                    continue;
                }
                if(pendingSince>=0) {
                    pendingSince=-1;
                    Console.WriteLine("LINK_READY"); Console.Out.Flush();
                }
                EndPoint remote=new IPEndPoint(IPAddress.Any,0); SocketFlags flags=SocketFlags.None;
                IPPacketInformation packet; int count;
                try { count=s.ReceiveMessageFrom(buf,0,buf.Length,ref flags,ref remote,out packet); }
                catch(SocketException e) {
                    if(e.SocketErrorCode==SocketError.TimedOut || e.SocketErrorCode==SocketError.MessageSize) continue;
                    if(Validate(id,out linkReady)==index && !linkReady) continue;
                    throw;
                }
                if(packet.Interface!=index || ((IPEndPoint)remote).Port!=68 || (flags&SocketFlags.Truncated)!=0) continue;
                if(Validate(id,out linkReady)!=index) throw new InvalidOperationException("Adapter configuration changed.");
                if(!linkReady) continue;
                byte[] reply=Reply(buf,count);
                if(reply==null) continue;
                bool renewal=reply[242]==5 && Same(Part(buf,12,4),Lease) && (buf[10]&128)==0;
                // Check once more immediately before sending. If negotiation
                // interrupts the send, wait only when the same link is pending.
                if(Validate(id,out linkReady)!=index) throw new InvalidOperationException("Adapter configuration changed.");
                if(!linkReady) continue;
                try { Send(s,reply,index,renewal); }
                catch(SocketException) {
                    if(Validate(id,out linkReady)==index && !linkReady) continue;
                    throw;
                }
                Console.WriteLine(reply[242]==5?"LEASE 192.168.50.2":"DHCP "+reply[242]); Console.Out.Flush();
            }
        }
    }
}
