<#
.SYNOPSIS
  The app window for Universal Game Mode. "Game Mode.cmd" opens it.
.DESCRIPTION
  This file only shows the window. Every change to the PC is made by GameMode.ps1, which runs as a
  separate process, so you can read that one file to see everything Game Mode can do.
#>
param(
  [string]$ConfigFile = '',
  [string]$StateFile  = '',
  [switch]$NoShow     # builds the window without showing it (used for testing)
)

$Engine = Join-Path $PSScriptRoot 'GameMode.ps1'
$PowerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
try {
  Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, Microsoft.VisualBasic -ErrorAction Stop
  . $Engine -Action Load -ConfigFile $ConfigFile -StateFile $StateFile
} catch {
  # No window possible on this PC: use the text menu instead.
  Start-Process $PowerShellExe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Engine`" -Action Menu"
  exit 1
}

# One window is enough. A second start brings the first one to the front.
if (-not $NoShow) {
  $isFirst = $false
  $mutex = New-Object Threading.Mutex $true, 'Local\UniversalGameModeApp', ([ref]$isFirst)
  if (-not $isFirst) { [void](New-Object -ComObject WScript.Shell).AppActivate('Universal Game Mode'); exit 0 }
}

$UiFile = Join-Path (Split-Path -Parent $StateFile) 'ui.json'   # remembers which apps to leave open

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="Universal Game Mode" Width="900" Height="640" MinWidth="780" MinHeight="560" WindowStartupLocation="CenterScreen"
  Background="#0E1217" Foreground="#E8EDF2" FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <WindowChrome.WindowChrome><WindowChrome CaptionHeight="40" ResizeBorderThickness="6" GlassFrameThickness="0,0,0,1" CornerRadius="0"/></WindowChrome.WindowChrome>
  <Window.Resources>
    <SolidColorBrush x:Key="Accent" Color="#35E0A1"/><SolidColorBrush x:Key="Panel" Color="#161C24"/><SolidColorBrush x:Key="Line" Color="#27303B"/>
    <SolidColorBrush x:Key="Muted" Color="#9AA7B5"/><SolidColorBrush x:Key="Warn" Color="#FFC466"/><SolidColorBrush x:Key="StateBrush" Color="#566373"/>
    <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate><Rectangle Margin="-3" RadiusX="9" RadiusY="9" Stroke="#FFFFFF" StrokeThickness="1.5"/></ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#E8EDF2"/><Setter Property="Background" Value="#222B36"/><Setter Property="Padding" Value="16,9"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}"><Setter Property="Background" Value="#35E0A1"/><Setter Property="Foreground" Value="#06251A"/><Setter Property="FontWeight" Value="SemiBold"/></Style>
    <Style x:Key="Caption" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}"><Setter Property="Background" Value="Transparent"/><Setter Property="FontFamily" Value="Segoe MDL2 Assets"/><Setter Property="FontSize" Value="10"/><Setter Property="Width" Value="44"/><Setter Property="Height" Value="32"/><Setter Property="Padding" Value="0"/><Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/></Style>
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#9AA7B5"/><Setter Property="Margin" Value="0,2"/><Setter Property="Cursor" Value="Hand"/><Setter Property="GroupName" Value="nav"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" CornerRadius="7" Padding="12,10" Background="Transparent"><StackPanel Orientation="Horizontal"><TextBlock Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="16" Width="28" VerticalAlignment="Center"/><ContentPresenter VerticalAlignment="Center"/></StackPanel></Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#E8EDF2"/></Trigger><Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="#222B36"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#E8EDF2"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <DockPanel Background="Transparent"><Border x:Name="t" DockPanel.Dock="Right" Width="42" Height="24" CornerRadius="12" Background="#36414E" VerticalAlignment="Center"><Ellipse x:Name="k" Width="18" Height="18" Fill="#E8EDF2" HorizontalAlignment="Left" Margin="3,0"/></Border><ContentPresenter VerticalAlignment="Center"/></DockPanel>
        <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="t" Property="Background" Value="#35E0A1"/><Setter TargetName="k" Property="HorizontalAlignment" Value="Right"/><Setter TargetName="k" Property="Fill" Value="#06251A"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="TextBox"><Setter Property="Background" Value="#0E1217"/><Setter Property="Foreground" Value="#FFFFFF"/><Setter Property="CaretBrush" Value="#FFFFFF"/><Setter Property="BorderBrush" Value="#3A4653"/><Setter Property="Padding" Value="9,7"/><Setter Property="FontSize" Value="15"/></Style>
    <Style x:Key="Thumb" TargetType="Thumb"><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Thumb"><Border x:Name="b" Background="#3A4653" CornerRadius="3" Margin="2,0"/><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#566373"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
    <Style x:Key="Blank" TargetType="RepeatButton"><Setter Property="Focusable" Value="False"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="ScrollBar"><Setter Property="Width" Value="10"/><Setter Property="MinWidth" Value="10"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
      <Grid Background="Transparent"><Track x:Name="PART_Track" IsDirectionReversed="True"><Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource Blank}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton><Track.Thumb><Thumb Style="{StaticResource Thumb}"/></Track.Thumb><Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource Blank}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton></Track></Grid>
    </ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="ComboBoxItem"><Setter Property="Foreground" Value="#E8EDF2"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem"><Border x:Name="b" Padding="10,7" Background="Transparent"><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property="IsHighlighted" Value="True"><Setter TargetName="b" Property="Background" Value="#2C3744"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="ComboBox"><Setter Property="Foreground" Value="#FFFFFF"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox"><Grid>
      <ToggleButton Focusable="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"><ToggleButton.Template><ControlTemplate TargetType="ToggleButton"><Border Background="#0E1217" BorderBrush="#3A4653" BorderThickness="1"><TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="#9AA7B5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,11,0"/></Border></ControlTemplate></ToggleButton.Template></ToggleButton>
      <ContentPresenter IsHitTestVisible="False" Content="{TemplateBinding SelectionBoxItem}" Margin="11,0,28,0" VerticalAlignment="Center"/>
      <Popup x:Name="PART_Popup" IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" Focusable="False" AllowsTransparency="True"><Border Background="#1B232D" BorderBrush="#3A4653" BorderThickness="1" MinWidth="{TemplateBinding ActualWidth}" MaxHeight="{TemplateBinding MaxDropDownHeight}"><ScrollViewer><ItemsPresenter/></ScrollViewer></Border></Popup>
    </Grid></ControlTemplate></Setter.Value></Setter></Style>
    <Style x:Key="Card" TargetType="Border"><Setter Property="Background" Value="{StaticResource Panel}"/><Setter Property="BorderBrush" Value="{StaticResource Line}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="10"/><Setter Property="Padding" Value="18"/></Style>
    <Style x:Key="H1" TargetType="TextBlock"><Setter Property="FontSize" Value="24"/><Setter Property="FontWeight" Value="SemiBold"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="Foreground" Value="{StaticResource Muted}"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
    <Style x:Key="Label" TargetType="TextBlock" BasedOn="{StaticResource Sub}"><Setter Property="FontSize" Value="13"/><Setter Property="Margin" Value="0,0,0,5"/></Style>
  </Window.Resources>
  <Grid><Grid.RowDefinitions><RowDefinition Height="40"/><RowDefinition/></Grid.RowDefinitions><Grid.ColumnDefinitions><ColumnDefinition Width="200"/><ColumnDefinition/></Grid.ColumnDefinitions>
    <Border Grid.RowSpan="2" Background="#12171E" BorderBrush="{StaticResource Line}" BorderThickness="0,0,1,0"/>
    <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right"><Button x:Name="BtnMin" Style="{StaticResource Caption}" Content="&#xE921;" AutomationProperties.Name="Minimize"/><Button x:Name="BtnClose" Style="{StaticResource Caption}" Content="&#xE8BB;" AutomationProperties.Name="Close"/></StackPanel>
    <DockPanel Grid.RowSpan="2" Margin="14,20,14,16" LastChildFill="False">
      <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="6,0,0,26"><Image x:Name="Logo" Width="38" Height="38"/><TextBlock Margin="11,0,0,0" VerticalAlignment="Center" FontWeight="SemiBold" FontSize="14" LineHeight="18">Universal<LineBreak/>Game Mode</TextBlock></StackPanel>
      <StackPanel DockPanel.Dock="Top">
        <RadioButton x:Name="NavHome" Style="{StaticResource Nav}" Tag="&#xE80F;" Content="Home" IsChecked="True"/>
        <RadioButton x:Name="NavMouse" Style="{StaticResource Nav}" Tag="&#xE962;" Content="Mouse"/>
        <RadioButton x:Name="NavApps" Style="{StaticResource Nav}" Tag="&#xE71D;" Content="Apps to close"/>
        <RadioButton x:Name="NavSettings" Style="{StaticResource Nav}" Tag="&#xE713;" Content="Settings"/>
      </StackPanel>
      <TextBlock x:Name="TxtVersion" DockPanel.Dock="Bottom" Style="{StaticResource Sub}" FontSize="12" Margin="12,0"/>
    </DockPanel>
    <Grid Grid.Row="1" Grid.Column="1" Margin="32,4,26,22">
      <ScrollViewer x:Name="PageHome" VerticalScrollBarVisibility="Auto"><StackPanel Margin="0,0,6,0">
        <Border x:Name="Notice" Background="#2A2314" BorderBrush="#5C4A1E" BorderThickness="1" CornerRadius="8" Padding="14,10" Margin="0,0,0,14" Visibility="Collapsed"><DockPanel><Button x:Name="BtnNotice" DockPanel.Dock="Right" Margin="12,0,0,0" Padding="12,6"/><TextBlock x:Name="TxtNotice" Foreground="{StaticResource Warn}" TextWrapping="Wrap" VerticalAlignment="Center"/></DockPanel></Border>
        <Button x:Name="BtnPower" Width="176" Height="176" Margin="0,10,0,0" HorizontalAlignment="Center"><Button.Template><ControlTemplate TargetType="Button">
          <Grid x:Name="g" Background="Transparent"><Ellipse Fill="#161C24" Stroke="{DynamicResource StateBrush}" StrokeThickness="7"/><Ellipse Margin="17" Fill="#1E2630"/><TextBlock Text="&#xE7E8;" FontFamily="Segoe MDL2 Assets" FontSize="62" Foreground="{DynamicResource StateBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/></Grid>
          <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="g" Property="Opacity" Value="0.88"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="g" Property="Opacity" Value="0.5"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Button.Template></Button>
        <TextBlock x:Name="TxtState" Style="{StaticResource H1}" HorizontalAlignment="Center" Margin="0,18,0,0"/>
        <TextBlock x:Name="TxtHint" Style="{StaticResource Sub}" HorizontalAlignment="Center" TextAlignment="Center" Margin="0,5,0,0"/>
        <ProgressBar x:Name="Busy" IsIndeterminate="True" Height="3" Width="220" Margin="0,12,0,0" Foreground="{StaticResource Accent}" Background="#222B36" BorderThickness="0" Visibility="Hidden"/>
        <UniformGrid Columns="3" Margin="-6,14,-6,0">
          <Border Style="{StaticResource Card}" Margin="6" Padding="16,13"><StackPanel><TextBlock Style="{StaticResource Label}" Text="Free memory"/><TextBlock x:Name="TxtRam" FontSize="17" FontWeight="SemiBold"/></StackPanel></Border>
          <Border Style="{StaticResource Card}" Margin="6" Padding="16,13"><StackPanel><TextBlock Style="{StaticResource Label}" Text="Power plan"/><TextBlock x:Name="TxtPlan" FontSize="17" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/></StackPanel></Border>
          <Border Style="{StaticResource Card}" Margin="6" Padding="16,13"><StackPanel><TextBlock Style="{StaticResource Label}" Text="Mouse settings"/><TextBlock x:Name="TxtMouse" FontSize="17" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/></StackPanel></Border>
        </UniformGrid>
        <Border x:Name="ResultCard" Style="{StaticResource Card}" Margin="0,8,0,0" Visibility="Collapsed"><StackPanel><TextBlock x:Name="TxtResult" FontWeight="SemiBold" Margin="0,0,0,8"/><StackPanel x:Name="Results"/></StackPanel></Border>
      </StackPanel></ScrollViewer>

      <ScrollViewer x:Name="PageMouse" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Margin="0,0,6,0">
        <TextBlock Style="{StaticResource H1}" Text="Mouse settings"/>
        <TextBlock Style="{StaticResource Sub}" Margin="0,5,0,16" Text="Optional. Uses Raw Accel, a free mouse acceleration driver by other developers, to make slow aim steadier and fast flicks easier. Some games or tournaments may not allow it."/>
        <Border x:Name="CardInstall" Style="{StaticResource Card}" Visibility="Collapsed"><StackPanel><TextBlock FontWeight="SemiBold" Text="Raw Accel is not installed"/><TextBlock Style="{StaticResource Sub}" Margin="0,5,0,14" Text="Game Mode works fine without it. If you want it, this downloads the official version, checks it and runs its installer. You need to restart the PC once."/><Button x:Name="BtnInstall" Style="{StaticResource Primary}" HorizontalAlignment="Left" Content="Install Raw Accel"/></StackPanel></Border>
        <Border x:Name="CardRestart" Background="#2A2314" BorderBrush="#5C4A1E" BorderThickness="1" CornerRadius="8" Padding="14,10" Margin="0,0,0,14" Visibility="Collapsed"><DockPanel><Button x:Name="BtnRestart" DockPanel.Dock="Right" Margin="12,0,0,0" Padding="12,6" Content="Restart PC"/><TextBlock Foreground="{StaticResource Warn}" TextWrapping="Wrap" VerticalAlignment="Center" Text="Raw Accel is installed, but it starts working only after you restart the PC. You can fill in your settings first."/></DockPanel></Border>
        <Border x:Name="CardMouse" Style="{StaticResource Card}"><StackPanel>
          <Grid><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="16"/><ColumnDefinition Width="1.4*"/><ColumnDefinition Width="16"/><ColumnDefinition/></Grid.ColumnDefinitions>
            <StackPanel><TextBlock Style="{StaticResource Label}" Text="Mouse DPI"/><TextBox x:Name="InDpi" AutomationProperties.Name="Mouse DPI"/></StackPanel>
            <StackPanel Grid.Column="2"><TextBlock Style="{StaticResource Label}" Text="Game"/><ComboBox x:Name="InGame" Height="36" FontSize="15" AutomationProperties.Name="Game"/></StackPanel>
            <StackPanel Grid.Column="4"><TextBlock x:Name="LblSens" Style="{StaticResource Label}" Text="Sensitivity"/><TextBox x:Name="InSens" AutomationProperties.Name="Sensitivity"/></StackPanel>
          </Grid>
          <TextBlock x:Name="TxtExample" Style="{StaticResource Sub}" FontSize="12" Margin="0,7,0,0"/>
          <UniformGrid Columns="3" Margin="0,16,0,0">
            <StackPanel><TextBlock Style="{StaticResource Label}" Text="Mouse movement for a full turn"/><TextBlock x:Name="OutTurn" FontSize="22" FontWeight="SemiBold" Text="-"/></StackPanel>
            <StackPanel><TextBlock Style="{StaticResource Label}" Text="Slow, careful aim"/><TextBlock x:Name="OutSlow" FontSize="22" FontWeight="SemiBold" Text="-"/></StackPanel>
            <StackPanel><TextBlock Style="{StaticResource Label}" Text="Fast flicks"/><TextBlock x:Name="OutFast" FontSize="22" FontWeight="SemiBold" Text="-"/></StackPanel>
          </UniformGrid>
          <TextBlock x:Name="TxtMouseNote" Style="{StaticResource Sub}" Margin="0,10,0,0"/>
          <WrapPanel Margin="0,16,0,0"><Button x:Name="BtnMouseSave" Style="{StaticResource Primary}" Content="Use these settings" Margin="0,0,10,0"/><Button x:Name="BtnMouseOwn" Content="Keep my own Raw Accel settings" Margin="0,0,10,0"/><Button x:Name="BtnMouseOff" Content="Turn off"/></WrapPanel>
        </StackPanel></Border>
        <ProgressBar x:Name="BusyMouse" IsIndeterminate="True" Height="3" Margin="2,16,0,0" Foreground="{StaticResource Accent}" Background="#222B36" BorderThickness="0" Visibility="Collapsed"/>
        <TextBlock x:Name="TxtMouseResult" TextWrapping="Wrap" Margin="2,14,0,0"/>
      </StackPanel></ScrollViewer>

      <DockPanel x:Name="PageApps" Visibility="Collapsed">
        <TextBlock DockPanel.Dock="Top" Style="{StaticResource H1}" Text="Apps to close"/>
        <TextBlock DockPanel.Dock="Top" Style="{StaticResource Sub}" Margin="0,5,0,14" Text="Apps that are switched on here close when you turn Game Mode on. You always see the list first. They are not opened again afterwards."/>
        <Button x:Name="BtnEditApps" DockPanel.Dock="Bottom" HorizontalAlignment="Left" Margin="0,14,0,0" Content="Add or edit apps in Notepad"/>
        <Border Style="{StaticResource Card}" Padding="18,4"><ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="AppList" Margin="0,0,10,0"/></ScrollViewer></Border>
      </DockPanel>

      <ScrollViewer x:Name="PageSettings" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Margin="0,0,6,0">
        <TextBlock Style="{StaticResource H1}" Text="Settings" Margin="0,0,0,14"/>
        <Border Style="{StaticResource Card}"><StackPanel>
          <CheckBox x:Name="SetPlan" AutomationProperties.Name="High performance power plan"><TextBlock TextWrapping="Wrap" Margin="0,0,14,0">High performance power plan<LineBreak/><Run Foreground="#9AA7B5" FontSize="12.5">Skipped on battery. Your old plan comes back when you turn Game Mode off.</Run></TextBlock></CheckBox>
          <CheckBox x:Name="SetKeep" Margin="0,16,0,0" AutomationProperties.Name="Keep Windows Search paused"><TextBlock TextWrapping="Wrap" Margin="0,0,14,0">Keep Windows Search paused<LineBreak/><Run Foreground="#9AA7B5" FontSize="12.5">Nothing can start it again while Game Mode is on. It comes back when you turn Game Mode off or restart.</Run></TextBlock></CheckBox>
          <CheckBox x:Name="SetUpdate" Margin="0,16,0,0" AutomationProperties.Name="Pause Windows Update"><TextBlock TextWrapping="Wrap" Margin="0,0,14,0">Pause Windows Update while gaming<LineBreak/><Run Foreground="#9AA7B5" FontSize="12.5">Skipped while an update is installing or waiting for a restart.</Run></TextBlock></CheckBox>
          <CheckBox x:Name="SetRaw" Margin="0,16,0,0" AutomationProperties.Name="Check for Raw Accel updates"><TextBlock TextWrapping="Wrap" Margin="0,0,14,0">Check for Raw Accel updates after playing<LineBreak/><Run Foreground="#9AA7B5" FontSize="12.5">Only if you use the mouse settings. Nothing installs without asking.</Run></TextBlock></CheckBox>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}" Margin="0,14,0,0"><StackPanel><TextBlock FontWeight="SemiBold" Text="Tools"/><WrapPanel Margin="0,12,0,-8"><Button x:Name="BtnPreview" Content="Preview changes" Margin="0,0,10,8"/><Button x:Name="BtnShortcut" Content="Make desktop shortcut" Margin="0,0,10,8"/><Button x:Name="BtnRawUpdate" Content="Update Raw Accel" Margin="0,0,10,8"/><Button x:Name="BtnText" Content="Open text version" Margin="0,0,10,8"/></WrapPanel><TextBlock x:Name="TxtTools" Style="{StaticResource Sub}" Margin="0,10,0,0" Visibility="Collapsed"/></StackPanel></Border>
        <Border Style="{StaticResource Card}" Margin="0,14,0,0"><StackPanel><TextBlock FontWeight="SemiBold" Text="About"/><TextBlock Style="{StaticResource Sub}" Margin="0,6,0,12" Text="Free and open source. No account, no ads and no tracking. It goes online only to check, download or update Raw Accel from GitHub. It does not touch games, anti-cheat or Windows Defender."/><Button x:Name="BtnGitHub" HorizontalAlignment="Left" Content="Open GitHub page"/></StackPanel></Border>
      </StackPanel></ScrollViewer>
    </Grid>
    <Grid x:Name="Overlay" Grid.RowSpan="2" Grid.ColumnSpan="2" Background="#CC080B0F" Visibility="Collapsed" KeyboardNavigation.TabNavigation="Cycle"><Border Style="{StaticResource Card}" Width="450" VerticalAlignment="Center" Padding="24"><StackPanel>
      <TextBlock x:Name="DlgTitle" FontSize="19" FontWeight="SemiBold" TextWrapping="Wrap"/><ScrollViewer MaxHeight="270" VerticalScrollBarVisibility="Auto" Margin="0,10,0,20"><TextBlock x:Name="DlgBody" Style="{StaticResource Sub}" LineHeight="21"/></ScrollViewer>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right"><Button x:Name="Dlg3"/><Button x:Name="Dlg2" Margin="10,0,0,0"/><Button x:Name="Dlg1" Style="{StaticResource Primary}" Margin="10,0,0,0"/></StackPanel>
    </StackPanel></Border></Grid>
  </Grid>
</Window>
'@
$Window = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
$Ui = @{}
foreach ($node in $xaml.SelectNodes('//*[@*[local-name()="Name" and namespace-uri()="http://schemas.microsoft.com/winfx/2006/xaml"]]')) {
  $name = $node.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml'); $found = $Window.FindName($name); if ($found) { $Ui[$name] = $found }
}
$iconFile = Join-Path $PSScriptRoot 'assets\icon.ico'; $logoFile = Join-Path $PSScriptRoot 'assets\logo.png'
if (Test-Path -LiteralPath $iconFile) { $Window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri $iconFile)) }
if (Test-Path -LiteralPath $logoFile) { $Ui.Logo.Source = [Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri $logoFile)) }
$Ui.TxtVersion.Text = "Version $Version beta"
$script:isOn = $false; $script:job = $null; $script:dialog = @(); $script:filling = $false; $script:programMissing = $false
$JobButtons = 'BtnPower', 'BtnNotice', 'BtnInstall', 'BtnRestart', 'BtnMouseSave', 'BtnMouseOwn', 'BtnMouseOff', 'BtnPreview', 'BtnRawUpdate'

function Show-Part($Element, [bool]$Visible) { $Element.Visibility = if ($Visible) { 'Visible' } else { 'Collapsed' } }
function New-Brush([string]$Color) { [Windows.Media.BrushConverter]::new().ConvertFromString($Color) }

# ---------- dialog inside the window ----------
function Show-Question([string]$Title, [string]$Body, [object[]]$Buttons) {   # each button: text, action
  $Ui.DlgTitle.Text = $Title; $Ui.DlgBody.Text = $Body; $script:dialog = $Buttons
  for ($i = 1; $i -le 3; $i++) { $b = $Ui["Dlg$i"]; Show-Part $b ($i -le $Buttons.Count); if ($i -le $Buttons.Count) { $b.Content = $Buttons[$i - 1].Text } }
  Show-Part $Ui.Overlay $true; [void]$Ui.Dlg1.Focus()
}
function Close-Question([int]$Number) {
  Show-Part $Ui.Overlay $false
  $action = if ($Number -le $script:dialog.Count) { $script:dialog[$Number - 1].Action }
  $script:dialog = @(); if ($action) { & $action }
}

# ---------- running GameMode.ps1 ----------
function Start-Engine([string]$Arguments, [scriptblock]$Done, [scriptblock]$Progress) {
  if ($script:job) { return }
  $info = New-Object Diagnostics.ProcessStartInfo $PowerShellExe
  $info.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$Engine`" -ConfigFile `"$ConfigFile`" -StateFile `"$StateFile`" $Arguments"
  $info.UseShellExecute = $false; $info.CreateNoWindow = $true; $info.RedirectStandardOutput = $true; $info.RedirectStandardInput = $true
  $process = [Diagnostics.Process]::Start($info); $process.StandardInput.Close()
  $script:job = @{ Process = $process; Next = $process.StandardOutput.ReadLineAsync(); Lines = @(); Ended = $false; Done = $Done; Progress = $Progress }
  foreach ($n in $JobButtons) { $Ui[$n].IsEnabled = $false }
  $Ui.Busy.Visibility = 'Visible'; Show-Part $Ui.BusyMouse $true; $jobTimer.Start()
}
function Complete-Engine {
  # Lines are read as they arrive, so long steps can show what they are doing.
  while (-not $script:job.Ended -and $script:job.Next.IsCompleted) {
    $line = $script:job.Next.Result
    if ($null -eq $line) { $script:job.Ended = $true; break }
    $script:job.Next = $script:job.Process.StandardOutput.ReadLineAsync(); $line = $line.Trim()
    if (-not $line -or $line -match '^(===|DRY RUN)' -or $line -eq 'Windows will ask for permission. Click Yes.') { continue }
    $script:job.Lines += $line; if ($script:job.Progress) { & $script:job.Progress $line }
  }
  if (-not $script:job.Ended -or -not $script:job.Process.HasExited) { return }
  $jobTimer.Stop(); $finished = $script:job; $script:job = $null
  foreach ($n in $JobButtons) { $Ui[$n].IsEnabled = $true }
  $Ui.Busy.Visibility = 'Hidden'; Show-Part $Ui.BusyMouse $false
  $lines = @($finished.Lines)
  & $finished.Done $lines $finished.Process.ExitCode
}
function Open-Console([string]$Arguments) {
  Start-Process $PowerShellExe -ArgumentList "-NoProfile -NoExit -ExecutionPolicy Bypass -File `"$Engine`" -ConfigFile `"$ConfigFile`" -StateFile `"$StateFile`" $Arguments"
}
function Show-Result([string]$Title, [string[]]$Lines) {
  $Ui.TxtResult.Text = $Title; $Ui.Results.Children.Clear()
  foreach ($line in $Lines) {
    $t = New-Object Windows.Controls.TextBlock; $t.TextWrapping = 'Wrap'
    if ($line -match '^\[\d/\d\] (.+)') { $t.Text = $Matches[1]; $t.Foreground = New-Brush '#9AA7B5'; $t.FontSize = 12.5; $t.Margin = '0,8,0,2' }
    else { $t.Text = $line; $t.Margin = '0,1'; if ($line -match 'still running|could not|did not|not given|refused|Skipped|stopped:|Note:') { $t.Foreground = New-Brush '#FFC466' } }
    [void]$Ui.Results.Children.Add($t)
  }
  Show-Part $Ui.ResultCard $true
}

# ---------- home ----------
function Set-Notice([string]$Text, [string]$Button, [scriptblock]$Action) {
  $Ui.TxtNotice.Text = $Text; $Ui.BtnNotice.Content = $Button; $script:noticeAction = $Action
  Show-Part $Ui.BtnNotice ([bool]$Button); Show-Part $Ui.Notice ([bool]$Text)
}
function Update-Memory {
  $pc = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
  $Ui.TxtRam.Text = '{0:N1} of {1:N0} GB' -f ($pc.AvailablePhysicalMemory / 1GB), ($pc.TotalPhysicalMemory / 1GB)
}
function Update-Status {
  $broken = $false; $now = $null
  try { $now = Get-CurrentState } catch { $broken = $true }
  $script:isOn = $broken -or [bool]$now
  $Window.Resources['StateBrush'] = New-Brush $(if ($script:isOn) { '#35E0A1' } else { '#8492A2' })
  $Ui.TxtState.Text = if ($script:isOn) { 'Game Mode is on' } else { 'Game Mode is off' }
  $Ui.TxtHint.Text = if ($script:isOn) { "You can close this window and play. Come back and press the button when you finish." } else { 'Press the button before you play.' }
  [Windows.Automation.AutomationProperties]::SetName($Ui.BtnPower, $(if ($script:isOn) { 'Turn Game Mode off' } else { 'Turn Game Mode on' }))
  $Ui.TxtPlan.Text = if ((powercfg /getactivescheme | Out-String) -match '\((.+)\)') { $Matches[1] } else { 'Unknown' }
  $setup = Read-RawAccelSetup
  $Ui.TxtMouse.Text = if (-not $setup -or $setup.enabled -ne $true) { 'Not used' } elseif ($setup.mode -eq 'existing') { 'Your own' } else { "$($setup.game)" }
  Update-Memory
  $back = @(Get-RunningService @($now.pausedServices))
  if ($broken) { Set-Notice 'The saved state cannot be read. Press the button to see what to do.' }
  elseif ($now.restarted) { Set-Notice 'You restarted the PC, but some changes are left. Turn Game Mode off to undo them.' }
  elseif ($back.Count) { Set-Notice "Windows started this again: $(@($back | ForEach-Object { $AllowedServices[$_] }) -join ', ')" 'Pause again' { Start-Engine '-Action PauseAgain' { param($l) Show-Result 'Pause again' $l; Update-Status } } }
  else { Set-Notice '' }
}
function Get-SkippedApp { try { @((Get-Content -LiteralPath $UiFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json).leaveOpen | Where-Object { $_ }) } catch { @() } }
function Get-ConfigFileData { Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
function Get-ListedApp {
  foreach ($app in @((Get-ConfigFileData).apps)) {
    $names = @($app.processes | ForEach-Object { "$_" -replace '\.exe$', '' } | Where-Object { $_ -and $_ -notmatch '[*?\[\]]' })
    $running = if ($names.Count) { @(Get-AppProcess $names) } else { @() }
    [pscustomobject]@{ Name = "$($app.name)"; Force = $app.force -eq $true; Running = $running.Count -gt 0; MB = [math]::Round(($running | Measure-Object WorkingSet64 -Sum).Sum / 1MB) }
  }
}
function Start-GameMode([string[]]$LeaveOpen) {
  $Ui.TxtState.Text = 'Turning on...'; $Ui.TxtHint.Text = 'If Windows asks for permission, click Yes.'
  $skip = @($LeaveOpen | ForEach-Object { $_ -replace '["|]', '' }) -join '|'
  Start-Engine "-Action Start -Yes -SkipApps `"$skip`"" { param($l, $code) Show-Result $(if ($code) { 'Game Mode was not turned on' } else { 'What changed' }) @($l | Where-Object { $_ -notmatch '^Ready\.' }); Update-Status }
}
function Invoke-PowerButton {
  if ($script:job) { return }
  if ($script:isOn) {
    $Ui.TxtState.Text = 'Turning off...'; $Ui.TxtHint.Text = 'If Windows asks for permission, click Yes.'
    Start-Engine '-Action Restore -Yes' { param($l, $code) Show-Result $(if ($code) { 'Some things need another try' } else { 'Everything is back to normal' }) $l; Update-Status; if (-not $code) { Test-RawAccelUpdate } }
    return
  }
  try { $apps = @(Get-ListedApp) } catch { Show-Result 'Game Mode was not turned on' @("config.json could not be read: $($_.Exception.Message)"); return }
  $skipped = @(Get-SkippedApp); $script:allApps = @($apps | ForEach-Object Name); $script:skippedNow = $skipped
  $closing = @($apps | Where-Object { $_.Running -and $skipped -notcontains $_.Name })
  # Apps that are not running now are left alone too, so nothing closes that was not shown.
  $script:leaveNow = @($apps | Where-Object { $closing -notcontains $_ } | ForEach-Object Name)
  if (-not $closing.Count) { Start-GameMode $script:allApps; return }
  $text = "Save your work first.`n`n" + (@($closing | ForEach-Object { "$($_.Name)   $($_.MB) MB$(if ($_.Force) { '   (closes without asking to save)' })" }) -join "`n")
  Show-Question 'Close these apps?' $text @(
    @{ Text = 'Close and turn on'; Action = { Start-GameMode $script:leaveNow } }, @{ Text = 'Leave them open'; Action = { Start-GameMode $script:allApps } }, @{ Text = 'Cancel'; Action = $null })
}
function Test-RawAccelUpdate {
  $setup = Read-RawAccelSetup
  try { if ((Get-ConfigFileData).checkRawAccelUpdates -eq $false) { return } } catch { return }
  if (-not $setup -or $setup.enabled -ne $true -or -not (Test-RawAccelDriver)) { return }
  Start-Engine "-Action UpdateRawAccel -DryRun -RawAccelPath `"$($setup.folder)`"" { param($l) if ("$l" -match 'Raw Accel ([\d.]+) is available') { Set-Notice "Raw Accel $($Matches[1]) is available." 'Update' { Show-UpdateQuestion $script:newVersion }; $script:newVersion = $Matches[1] } }
}

function Show-UpdateQuestion([string]$NewVersion) {
  Show-Question "Update Raw Accel to $NewVersion?" "It downloads the official version from GitHub, checks it and keeps your settings. Your old version is saved.`n`nDo not do this just before a match, because you may need to restart the PC." @(
    @{ Text = 'Update'; Action = { $Ui.NavSettings.IsChecked = $true; Show-Tool 'Starting...'; Start-Engine '-Action UpdateRawAccel -Yes -Now' { param($l) Show-Tool ($l -join "`n"); Update-Status } { param($line) Show-Tool $line } } }, @{ Text = 'Not now'; Action = $null })
}
function Find-Update {
  Show-Tool 'Checking...'
  Start-Engine '-Action UpdateRawAccel -DryRun' { param($l) if ("$l" -match 'Raw Accel ([\d.]+) is available') { Show-Tool "Raw Accel $($Matches[1]) is available."; Show-UpdateQuestion $Matches[1] } else { Show-Tool ($l -join "`n") } }
}

# ---------- mouse ----------
function Restart-Pc { Start-Process (Join-Path $env:SystemRoot 'System32\shutdown.exe') '/r /t 0' -WindowStyle Hidden }
function Show-RestartQuestion([string]$Title) {
  Show-Question $Title 'Save your work in other apps first. Raw Accel starts working after the restart.' @(@{ Text = 'Restart now'; Action = { Restart-Pc } }, @{ Text = 'Later'; Action = $null })
}
function Install-FromApp {
  $Ui.TxtMouseResult.Text = 'Starting...'
  Start-Engine '-Action InstallRawAccel -Yes' { param($l, $code)
    if ($code) {
      $reason = "$(@($l | Where-Object { $_ -match 'not installed:|not supported' })[0])"; if (-not $reason) { $reason = 'Raw Accel was not installed.' }
      $Ui.TxtMouseResult.Text = "$reason Nothing else was changed."
      if ($reason -match 'runtime is missing') {
        Show-Question 'One Microsoft file is missing' "Raw Accel needs the free Visual C++ runtime from Microsoft. Download and install it, then press Install Raw Accel again." @(@{ Text = 'Get it from Microsoft'; Action = { Start-Process 'https://aka.ms/vs/17/release/vc_redist.x64.exe' } }, @{ Text = 'Close'; Action = $null })
      }
    } else { $script:programMissing = $false; $Ui.TxtMouseResult.Text = 'Raw Accel is installed. Now enter your DPI, game and sensitivity above.' }
    Update-MousePage
  } { param($line) $Ui.TxtMouseResult.Text = $line }
}
function Read-Box($Box) { $n = 0.0; if ([double]::TryParse($Box.Text.Trim().Replace(',', '.'), 'Float', [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { $n } else { 0 } }
function Update-MousePreview {
  if ($script:filling) { return }
  $i = $Ui.InGame.SelectedIndex; $other = $i -ge $Games.Count
  $Ui.LblSens.Text = if ($other) { 'Full turn in cm' } else { 'Sensitivity' }
  $Ui.TxtExample.Text = if ($other) { 'Measure how many cm you move the mouse for a full 360 turn. 35 is a good guess.' } else { "For example, $($Games[$i].Example) in $($Games[$i].Name)." }
  $dpi = Read-Box $Ui.InDpi; $value = Read-Box $Ui.InSens; $cm = 0
  if ($dpi -ge 100 -and $dpi -le 32000) { if ($other) { if ($value -ge 3 -and $value -le 300) { $cm = $value } } elseif ($value -ge 0.001 -and $value -le 100) { $cm = Get-TurnCm $dpi $value $Games[$i].Yaw } }
  $Ui.BtnMouseSave.IsEnabled = $cm -gt 0 -and -not $script:job; $script:turn = $cm
  if (-not $cm) { $Ui.OutTurn.Text = '-'; $Ui.OutSlow.Text = '-'; $Ui.OutFast.Text = '-'; $Ui.TxtMouseNote.Text = 'Enter your mouse DPI and sensitivity to see your settings.'; return }
  $typical = if ($other) { 40 } else { $Games[$i].TypicalCm }; $t = Get-RawAccelTuning $cm $typical
  $Ui.OutTurn.Text = '{0:N1} cm' -f $cm; $Ui.OutSlow.Text = '{0:N0}%' -f (100 * $t.Multiplier); $Ui.OutFast.Text = 'up to {0:N0}%' -f (100 * $t.Multiplier * $t.Limit)
  $Ui.TxtMouseNote.Text = if ($cm -lt 5 -or $cm -gt 150) { 'This is very unusual. Please check your numbers for a typing mistake.' } elseif ($other) { 'Compared with your normal speed. A starting point, not a proven best setting.' } else { "Compared with your normal speed. Professionals typically use about $typical cm for a full turn." }
}
function Update-MousePage {
  $installed = (Test-RawAccelDriver) -and -not $script:programMissing; Show-Part $Ui.CardRestart ($installed -and -not (Test-RawAccelRunning)); Show-Part $Ui.CardInstall (-not $installed); Show-Part $Ui.CardMouse $installed
  $Ui.BtnMouseOff.IsEnabled = (Read-RawAccelSetup).enabled -eq $true; Update-MousePreview
}
function Save-Mouse([string]$Choice) {
  $inv = [Globalization.CultureInfo]::InvariantCulture; $arguments = "-Action SetupRawAccel -RawAccelChoice $Choice"
  if ($Choice -eq 'profile') {
    $value = (Read-Box $Ui.InSens).ToString($inv); $i = $Ui.InGame.SelectedIndex
    $arguments += " -Dpi $((Read-Box $Ui.InDpi).ToString($inv)) " + $(if ($i -ge $Games.Count) { "-TurnCm $value" } else { "-GameNumber $($i + 1) -Sensitivity $value" })
  }
  $Ui.TxtMouseResult.Text = 'Saving...'
  Start-Engine $arguments { param($l, $code)
    if ($code -and "$l" -match 'Raw Accel is not installed') { $script:programMissing = $true; $Ui.TxtMouseResult.Text = 'The Raw Accel program was not found. Install it again to continue.'; Update-MousePage; return }
    $extra = if ($script:isOn) { ' Turn Game Mode off and on again to use it.' } else { ' It is used the next time you turn Game Mode on.' }
    $setup = Read-RawAccelSetup
    $Ui.TxtMouseResult.Text = if ($code) { "$l" } elseif ($setup.enabled -ne $true) { 'Mouse settings are off.' } elseif ($setup.mode -eq 'existing') { "Saved. Game Mode uses your own Raw Accel settings.$extra" } else { "Saved for $($setup.game).$extra$(if (-not (Test-RawAccelRunning)) { ' Restart the PC first.' })" }
    Update-Status; Update-MousePage
    if (-not $code -and $setup.enabled -eq $true -and -not (Test-RawAccelRunning)) { Show-RestartQuestion 'Settings saved. Restart the PC now?' }
  }
}

# ---------- apps and settings ----------
function Update-AppPage {
  $Ui.AppList.Children.Clear()
  try { $apps = @(Get-ListedApp) } catch { $t = New-Object Windows.Controls.TextBlock; $t.Text = "config.json could not be read: $($_.Exception.Message)"; $t.TextWrapping = 'Wrap'; $t.Margin = '0,12'; [void]$Ui.AppList.Children.Add($t); return }
  $skipped = @(Get-SkippedApp)
  foreach ($app in $apps) {
    $c = New-Object Windows.Controls.CheckBox; $c.Tag = $app.Name; $c.Margin = '0,11'; $c.IsChecked = $skipped -notcontains $app.Name
    [Windows.Automation.AutomationProperties]::SetName($c, "Close $($app.Name)")
    $t = New-Object Windows.Controls.TextBlock; [void]$t.Inlines.Add($app.Name)
    $note = New-Object Windows.Documents.Run ("   " + $(if ($app.Running) { "running, $($app.MB) MB" } else { 'not running' }) + $(if ($app.Force) { ', closes without asking to save' })); $note.Foreground = New-Brush $(if ($app.Running) { '#35E0A1' } else { '#9AA7B5' }); $note.FontSize = 12.5
    [void]$t.Inlines.Add($note); $c.Content = $t; $c.Add_Click({ Save-AppChoice }); [void]$Ui.AppList.Children.Add($c)
  }
}
function Save-AppChoice {
  $off = @($Ui.AppList.Children | Where-Object { $_ -is [Windows.Controls.CheckBox] -and -not $_.IsChecked } | ForEach-Object { "$($_.Tag)" })
  $folder = Split-Path -Parent $UiFile; if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force | Out-Null }
  [pscustomobject]@{ leaveOpen = $off } | ConvertTo-Json | Set-Content -LiteralPath $UiFile -Encoding UTF8
}
$SettingNames = @{ SetPlan = 'highPerformancePlan'; SetKeep = 'keepServicesPaused'; SetUpdate = 'pauseWindowsUpdate'; SetRaw = 'checkRawAccelUpdates' }
function Update-SettingsPage { try { $c = Get-ConfigFileData } catch { $c = $null }; foreach ($k in $SettingNames.Keys) { $v = $c.($SettingNames[$k]); $Ui[$k].IsEnabled = $v -is [bool]; $Ui[$k].IsChecked = $v -eq $true } }
function Save-Setting([string]$Key) {
  # Only the one value is replaced, so your own layout of config.json stays.
  $text = [IO.File]::ReadAllText($ConfigFile); $value = "$([bool]$Ui[$Key].IsChecked)".ToLower()
  $new = [regex]::Replace($text, "(`"$($SettingNames[$Key])`"\s*:\s*)(true|false)", "`${1}$value")
  try { [void]($new | ConvertFrom-Json); [IO.File]::WriteAllText($ConfigFile, $new, (New-Object Text.UTF8Encoding $false)) } catch { Show-Tool "The setting could not be saved: $($_.Exception.Message)" }
  Update-SettingsPage
}
function Show-Tool([string]$Text) { $Ui.TxtTools.Text = $Text; Show-Part $Ui.TxtTools $true }
function New-Shortcut { (New-GameModeShortcut 6>&1 | ForEach-Object { "$_" }) -join ' ' }

function Show-Page([string]$Name) {
  foreach ($p in 'Home', 'Mouse', 'Apps', 'Settings') { Show-Part $Ui["Page$p"] ($p -eq $Name) }
  switch ($Name) { 'Home' { if (-not $script:job) { Update-Status } } 'Mouse' { Update-MousePage } 'Apps' { Update-AppPage } 'Settings' { Update-SettingsPage } }
}

# ---------- events ----------
$jobTimer = New-Object Windows.Threading.DispatcherTimer; $jobTimer.Interval = [TimeSpan]::FromMilliseconds(250); $jobTimer.Add_Tick({ Complete-Engine })
# Only while the window can be seen, so it does nothing while you play.
$ramTimer = New-Object Windows.Threading.DispatcherTimer; $ramTimer.Interval = [TimeSpan]::FromSeconds(3); $ramTimer.Add_Tick({ Update-Memory })
foreach ($p in 'Home', 'Mouse', 'Apps', 'Settings') { $Ui["Nav$p"].Tag = $Ui["Nav$p"].Tag; $Ui["Nav$p"].Add_Checked({ Show-Page ($this.Name -replace '^Nav', '') }) }
$Ui.BtnMin.Add_Click({ $Window.WindowState = 'Minimized' }); $Ui.BtnClose.Add_Click({ $Window.Close() })
$Ui.BtnPower.Add_Click({ Invoke-PowerButton }); $Ui.BtnNotice.Add_Click({ if ($script:noticeAction) { & $script:noticeAction } })
$Ui.Dlg1.Add_Click({ Close-Question 1 }); $Ui.Dlg2.Add_Click({ Close-Question 2 }); $Ui.Dlg3.Add_Click({ Close-Question 3 })
$Window.Add_PreviewKeyDown({ if ($_.Key -eq 'Escape' -and $Ui.Overlay.Visibility -eq 'Visible') { Close-Question 9; $_.Handled = $true } })
$Ui.InDpi.Add_TextChanged({ Update-MousePreview }); $Ui.InSens.Add_TextChanged({ Update-MousePreview }); $Ui.InGame.Add_SelectionChanged({ Update-MousePreview })
$Ui.BtnMouseSave.Add_Click({
  if ($script:turn -lt 5 -or $script:turn -gt 150) { Show-Question 'Are these numbers right?' ('They mean {0:N1} cm of mouse movement for a full turn, which is very unusual.' -f $script:turn) @(@{ Text = 'Yes, use them'; Action = { Save-Mouse 'profile' } }, @{ Text = 'Go back'; Action = $null }) }
  else { Save-Mouse 'profile' } })
$Ui.BtnMouseOwn.Add_Click({ Save-Mouse 'existing' }); $Ui.BtnMouseOff.Add_Click({ Save-Mouse 'off' }); $Ui.BtnInstall.Add_Click({
  Show-Question 'Install Raw Accel?' "This downloads the official version (about 1.5 MB) from GitHub and checks that it is genuine.`n`nThen the Raw Accel installer opens in its own small window:`n1. Click Yes when Windows asks.`n2. When it says it is finished, press any key in that window.`n`nYou need to restart the PC once. Some games or tournaments may not allow mouse acceleration." @(@{ Text = 'Install'; Action = { Install-FromApp } }, @{ Text = 'Cancel'; Action = $null }) })
$Ui.BtnRestart.Add_Click({ Show-RestartQuestion 'Restart the PC now?' })
$Ui.BtnEditApps.Add_Click({ Start-Process notepad.exe -ArgumentList "`"$ConfigFile`"" })
foreach ($k in $SettingNames.Keys) { $Ui[$k].Add_Click({ Save-Setting $this.Name }) }
$Ui.BtnPreview.Add_Click({
  $skip = @(Get-SkippedApp | ForEach-Object { $_ -replace '["|]', '' }) -join '|'
  Start-Engine "-Action Start -DryRun -SkipApps `"$skip`"" { param($l) $Ui.NavHome.IsChecked = $true; Show-Result 'Preview: nothing was changed' $l; $Ui.PageHome.ScrollToEnd() } })
$Ui.BtnShortcut.Add_Click({ Show-Tool (New-Shortcut) })
$Ui.BtnRawUpdate.Add_Click({ Find-Update }); $Ui.BtnText.Add_Click({ Open-Console '-Action Menu' })
$Ui.BtnGitHub.Add_Click({ Start-Process 'https://github.com/AyonO1/Universal-Game-Mode' })
$Window.Add_Activated({ if (-not $script:job) { if ($Ui.NavApps.IsChecked) { Update-AppPage } elseif ($Ui.NavMouse.IsChecked) { Update-MousePage } elseif ($Ui.NavHome.IsChecked) { Update-Status } } })
$Window.Add_StateChanged({ if ($Window.WindowState -eq 'Minimized') { $ramTimer.Stop() } else { $ramTimer.Start() } })
$Window.Add_Closing({ if ($script:job) { $_.Cancel = $true; $Ui.TxtHint.Text = 'Please wait a moment, it is still working.' } })
$Window.Add_ContentRendered({
  if ($Window.WindowState -eq 'Minimized') { $Window.WindowState = 'Normal' }; [void]$Window.Activate(); $ramTimer.Start()
  if (-not (Test-Path -LiteralPath $MenuFile)) {
    $folder = Split-Path -Parent $MenuFile; if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force | Out-Null }
    '{ "shortcutAsked": true }' | Set-Content -LiteralPath $MenuFile -Encoding UTF8
    Show-Question 'Welcome to Universal Game Mode' "Press the big button before you play, and again when you finish. Game Mode then puts your power plan and services back.`n`nWould you like a shortcut on your desktop?" @(@{ Text = 'Add shortcut'; Action = { Show-Result 'Desktop shortcut' @(New-Shortcut) } }, @{ Text = 'No thanks'; Action = $null })
  }
})

# ---------- first values ----------
$script:filling = $true
foreach ($g in $Games) { [void]$Ui.InGame.Items.Add($g.Name) }; [void]$Ui.InGame.Items.Add('Another game')
$saved = Read-RawAccelSetup; $index = @($Games | ForEach-Object Name).IndexOf("$($saved.game)"); $Ui.InGame.SelectedIndex = if ($saved.game -eq 'another game') { $Games.Count } else { [math]::Max(0, $index) }
if ($saved.dpi) { $inv = [Globalization.CultureInfo]::InvariantCulture; $Ui.InDpi.Text = ([double]$saved.dpi).ToString($inv); $Ui.InSens.Text = ([double]$(if ($saved.sensitivity) { $saved.sensitivity } else { $saved.cmPer360 })).ToString($inv) }
$script:filling = $false
Update-Status
if ($NoShow) { return }
[void]$Window.ShowDialog()
