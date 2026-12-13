// Makes the special files that the installer tests need: a reparse point of an
// unknown type, and cloud files like OneDrive's, through the Windows Cloud
// Files API. Used only on scratch folders by Install-Profile.Tests.ps1.
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class ReparseFixture
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Registration
    {
        public uint Size;
        [MarshalAs(UnmanagedType.LPWStr)] public string Name;
        [MarshalAs(UnmanagedType.LPWStr)] public string Version;
        public IntPtr Identity; public uint IdentityLength;
        public IntPtr FileIdentity; public uint FileIdentityLength;
        public Guid Provider;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Policies
    {
        public uint Size;
        public ushort Hydration, HydrationModifier, Population, PopulationModifier;
        public uint InSync, HardLink, Placeholder;
    }
    [DllImport("cldapi.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    static extern void CfRegisterSyncRoot(string path, ref Registration registration, ref Policies policies, uint flags);
    [DllImport("cldapi.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    static extern void CfUnregisterSyncRoot(string path);
    [DllImport("cldapi.dll", PreserveSig = false)]
    static extern void CfConvertToPlaceholder(SafeFileHandle file, byte[] identity, uint length, uint flags, IntPtr usn, IntPtr overlapped);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(SafeFileHandle file, uint code, byte[] input, int inputSize, IntPtr output, int outputSize, out int returned, IntPtr overlapped);

    static SafeFileHandle Open(string path)
    {
        // Read and write, share all, open existing, and don't follow links.
        var handle = CreateFile(path, 0xC0000000, 7, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
        if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error(), path);
        return handle;
    }
    static void Control(string path, uint code, byte[] data)
    {
        int returned;
        using (var handle = Open(path))
            if (!DeviceIoControl(handle, code, data, data.Length, IntPtr.Zero, 0, out returned, IntPtr.Zero))
                throw new Win32Exception(Marshal.GetLastWin32Error(), path);
    }
    // A type no program knows. The second value allows folders with contents.
    static byte[] Unknown(bool folder, byte[] data)
    {
        var buffer = new byte[24 + data.Length];
        BitConverter.GetBytes(folder ? 0x10000042u : 0x00000042u).CopyTo(buffer, 0);
        BitConverter.GetBytes((ushort)data.Length).CopyTo(buffer, 4);
        new Guid("6a5f3c1e-7d0b-4b52-9a3e-0f2d6c1b8e77").ToByteArray().CopyTo(buffer, 8);
        data.CopyTo(buffer, 24);
        return buffer;
    }
    public static void SetUnknown(string path, bool folder) { Control(path, 0x900A4, Unknown(folder, new byte[4])); }
    public static void ClearUnknown(string path, bool folder) { Control(path, 0x900AC, Unknown(folder, new byte[0])); }

    public static void RegisterCloudFolder(string path)
    {
        var identity = Marshal.StringToHGlobalUni("test");
        try
        {
            var registration = new Registration { Name = "Profile installer test", Version = "1", Provider = Guid.NewGuid(), Identity = identity, IdentityLength = 8 };
            registration.Size = (uint)Marshal.SizeOf<Registration>();
            var policies = new Policies { Hydration = 2, Population = 3 };
            policies.Size = (uint)Marshal.SizeOf<Policies>();
            CfRegisterSyncRoot(path, ref registration, ref policies, 0);
        }
        finally { Marshal.FreeHGlobal(identity); }
    }
    public static void UnregisterCloudFolder(string path) { CfUnregisterSyncRoot(path); }
    // The contents stay on this PC, as after OneDrive has uploaded a file.
    public static void ConvertToCloudFile(string path)
    {
        using (var handle = Open(path)) CfConvertToPlaceholder(handle, new byte[] { 1 }, 1, 1, IntPtr.Zero, IntPtr.Zero);
    }
}
