$ErrorActionPreference = "Stop"
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$outDir = if ($PSScriptRoot) { $PSScriptRoot } else { "C:\Users\KCAR24N20051\Desktop\Antigravity\바이크\report_4x3" }
New-Item -ItemType Directory -Path $outDir -Force | Out-Null

$bikeRoot   = Split-Path -Parent $outDir
$parentRoot = Split-Path -Parent $bikeRoot
$c2cLocalDir = if ($parentRoot) { Join-Path $parentRoot "당근" } else { "" }

$tmpDir = if ($env:TEMP) { $env:TEMP } elseif ($env:TMPDIR) { $env:TMPDIR } else { "/tmp" }
$tsBust = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

function Resolve-FreshestCsv([string]$localPath, [string]$remoteUrl, [string]$tmpName) {
    $remoteTmp = Join-Path $tmpDir $tmpName
    $hasLocal = ($localPath -and (Test-Path $localPath))
    $hasRemote = $false
    try {
        Invoke-WebRequest -Uri "${remoteUrl}?t=${tsBust}" -OutFile $remoteTmp -UseBasicParsing -TimeoutSec 20
        if ((Test-Path $remoteTmp) -and ((Get-Item $remoteTmp).Length -gt 200)) { $hasRemote = $true }
    } catch {}

    if ($hasLocal -and $hasRemote) {
        try {
            $locLast = (@(Import-Csv $localPath -Encoding UTF8))[-1].일자
            $remLast = (@(Import-Csv $remoteTmp -Encoding UTF8))[-1].일자
            if ([string]$remLast -gt [string]$locLast) { return $remoteTmp }
        } catch {}
        return $localPath
    } elseif ($hasLocal) {
        return $localPath
    } elseif ($hasRemote) {
        return $remoteTmp
    }
    throw "Required CSV not found locally ($localPath) or remotely ($remoteUrl)."
}

$localC2cCsv = if ($c2cLocalDir) { Join-Path $c2cLocalDir "competitor_trend.csv" } else { "" }
$localC2cJs  = if ($c2cLocalDir) { Join-Path $c2cLocalDir "competitor_trend_data.js" } else { "" }
$localBikeCsv = Join-Path $bikeRoot "competitor_trend.csv"

$c2cCsvPath  = Resolve-FreshestCsv $localC2cCsv "https://raw.githubusercontent.com/JisuKim-pokju82/c2c-car-trend-tracker/main/competitor_trend.csv" "c2c_car_weekly_tmp.csv"
$bikeCsvPath = Resolve-FreshestCsv $localBikeCsv "https://raw.githubusercontent.com/JisuKim-pokju82/c2c-bike-trend-tracker/main/competitor_trend.csv" "c2c_bike_weekly_tmp.csv"

$c2cJsPath = $localC2cJs
if (-not ($c2cJsPath -and (Test-Path $c2cJsPath)) -or ($c2cCsvPath -ne $localC2cCsv)) {
    $tmpJs = Join-Path $tmpDir "c2c_car_weekly_tmp.js"
    try {
        Invoke-WebRequest -Uri "https://raw.githubusercontent.com/JisuKim-pokju82/c2c-car-trend-tracker/main/competitor_trend_data.js?t=${tsBust}" -OutFile $tmpJs -UseBasicParsing -TimeoutSec 25
        if (Test-Path $tmpJs) { $c2cJsPath = $tmpJs }
    } catch {}
}

$c2cAll  = @(Import-Csv $c2cCsvPath -Encoding UTF8)
$bikeAll = @(Import-Csv $bikeCsvPath -Encoding UTF8)

$endRowC2c = $c2cAll[-1]
$endDate   = [datetime]::ParseExact($endRowC2c.일자, "yyyy-MM-dd", $null)
$prevTargetDate = $endDate.AddDays(-7)

$prevRowC2c = ($c2cAll | Where-Object { [datetime]::ParseExact($_.일자, "yyyy-MM-dd", $null) -le $prevTargetDate })[-1]
if (-not $prevRowC2c) { $prevRowC2c = $c2cAll[0] }
$prevDateC2c = [datetime]::ParseExact($prevRowC2c.일자, "yyyy-MM-dd", $null)

$endRowBike = $bikeAll[-1]
$endDateBike = [datetime]::ParseExact($endRowBike.일자, "yyyy-MM-dd", $null)
$prevRowBike = ($bikeAll | Where-Object { [datetime]::ParseExact($_.일자, "yyyy-MM-dd", $null) -le $endDateBike.AddDays(-7) })[-1]
if (-not $prevRowBike) { $prevRowBike = $bikeAll[1] }
$prevDateBike = [datetime]::ParseExact($prevRowBike.일자, "yyyy-MM-dd", $null)

$c2cW2 = @($c2cAll | Where-Object { $d = [datetime]::ParseExact($_.일자, "yyyy-MM-dd", $null); $d -gt $prevDateC2c -and $d -le $endDate })
$c2cW1 = @($c2cAll | Select-Object -Skip 1 | Where-Object { $d = [datetime]::ParseExact($_.일자, "yyyy-MM-dd", $null); $d -le $prevDateC2c -and $d -gt $prevDateC2c.AddDays(-7) })
if ($c2cW1.Count -eq 0) { $c2cW1 = @($c2cAll[0]) }

$bikeW2 = @($bikeAll | Where-Object { $d = [datetime]::ParseExact($_.일자, "yyyy-MM-dd", $null); $d -gt $prevDateBike -and $d -le $endDateBike })
$bikeW1 = @($bikeAll | Select-Object -Skip 1 | Where-Object { $d = [datetime]::ParseExact($_.일자, "yyyy-MM-dd", $null); $d -le $prevDateBike -and $d -gt $prevDateBike.AddDays(-7) })
if ($bikeW1.Count -eq 0) { $bikeW1 = @($bikeAll[0]) }

$c2cTrendRows  = @($c2cAll | Select-Object -Last 14)
$bikeTrendRows = @($bikeAll | Select-Object -Last 14)
$c2cSplitIdx   = [Array]::IndexOf(@($c2cTrendRows | ForEach-Object { $_.일자 }), $prevRowC2c.일자)
$bikeSplitIdx  = [Array]::IndexOf(@($bikeTrendRows | ForEach-Object { $_.일자 }), $prevRowBike.일자)

function Format-Signed([double]$diff, [double]$pct) {
    $sign = $(if ($diff -gt 0) { "+" } else { "" })
    $psign = $(if ($pct -gt 0) { "+" } else { "" })
    return ("{0}{1:N0} ({2}{3:0.0}%)" -f $sign, $diff, $psign, $pct)
}

function Get-PlatformStats($w1Rows, $w2Rows, $prevRow, $lastRow, [string]$totCol, [string]$newCol, [string]$soldCol, [string]$prCol) {
    $s1 = [double]$prevRow.$totCol
    $s2 = [double]$lastRow.$totCol
    $diff = $s2 - $s1
    $pct = $(if ($s1 -gt 0) { ($diff / $s1) * 100.0 } else { 0.0 })
    $w2NewSum  = ($w2Rows | Measure-Object -Property $newCol -Sum).Sum
    $w2SoldSum = ($w2Rows | Measure-Object -Property $soldCol -Sum).Sum
    $w2AvgStock = ($w2Rows | Measure-Object -Property $totCol -Average).Average
    $w2Turn = $(if ($w2AvgStock -gt 0) { ($w2SoldSum / $w2AvgStock) * 100.0 } else { 0.0 })
    $w1NewAvg  = ($w1Rows | Measure-Object -Property $newCol -Average).Average
    $w2NewAvg  = $w2NewSum / [math]::Max(1, $w2Rows.Count)
    $w1SoldAvg = ($w1Rows | Measure-Object -Property $soldCol -Average).Average
    $w2SoldAvg = $w2SoldSum / [math]::Max(1, $w2Rows.Count)
    $pr1 = [double]$prevRow.$prCol
    $pr2 = [double]$lastRow.$prCol
    return @{
        s1 = $s1; s2 = $s2; diff = $diff; pct = $pct;
        wowStr = Format-Signed $diff $pct;
        wowBadge = ("전주비 {0}{1:0.0}% ({2}{3:N0}대)" -f $(if ($pct -gt 0){"+"}else{""}), $pct, $(if ($diff -gt 0){"+"}else{""}), $diff);
        w2New = $w2NewSum; w2Sold = $w2SoldSum; w2Turn = $w2Turn;
        w1NewAvg = $w1NewAvg; w2NewAvg = $w2NewAvg;
        w1SoldAvg = $w1SoldAvg; w2SoldAvg = $w2SoldAvg;
        pr1 = $pr1; pr2 = $pr2
    }
}

$stDaangn = Get-PlatformStats $c2cW1 $c2cW2 $prevRowC2c $endRowC2c "당근_전체" "당근_신규등록" "당근_신규판매" "당근_평균가(만원)"
$stEncar  = Get-PlatformStats $c2cW1 $c2cW2 $prevRowC2c $endRowC2c "엔카개인_전체" "엔카개인_신규등록" "엔카개인_신규판매" "엔카개인_평균가(만원)"
$stKcar   = Get-PlatformStats $c2cW1 $c2cW2 $prevRowC2c $endRowC2c "케이카직거래_전체" "케이카_신규등록" "케이카_신규판매" "케이카_평균가(만원)"
$stKb     = Get-PlatformStats $c2cW1 $c2cW2 $prevRowC2c $endRowC2c "KB개인_전체" "KB개인_신규등록" "KB개인_신규판매" "KB개인_평균가(만원)"

$stPasso   = Get-PlatformStats $bikeW1 $bikeW2 $prevRowBike $endRowBike "파쏘_전체" "파쏘_신규등록" "파쏘_신규판매" "파쏘_평균가(만원)"
$stReit    = Get-PlatformStats $bikeW1 $bikeW2 $prevRowBike $endRowBike "라이트바겐_전체" "라이트바겐_신규등록" "라이트바겐_신규판매" "라이트바겐_평균가(만원)"
$stDBike   = Get-PlatformStats $bikeW1 $bikeW2 $prevRowBike $endRowBike "당근(최소치)_전체" "당근_신규등록" "당근_신규판매" "당근_평균가(만원)"
$stBatumae = Get-PlatformStats $bikeW1 $bikeW2 $prevRowBike $endRowBike "바튜매_전체(30일활성)" "바튜매_신규등록" "바튜매_신규판매" "바튜매_평균가(만원)"

$c2cTotPrev = $stDaangn.s1 + $stEncar.s1 + $stKcar.s1 + $stKb.s1
$c2cTotCurr = $stDaangn.s2 + $stEncar.s2 + $stKcar.s2 + $stKb.s2
$c2cTotDiff = $c2cTotCurr - $c2cTotPrev
$c2cTotPct  = ($c2cTotDiff / [math]::Max(1, $c2cTotPrev)) * 100.0
$c2cSoldSum = $stDaangn.w2Sold + $stEncar.w2Sold + $stKcar.w2Sold + $stKb.w2Sold

$bikeTotPrev = $stPasso.s1 + $stReit.s1 + $stDBike.s1 + $stBatumae.s1
$bikeTotCurr = $stPasso.s2 + $stReit.s2 + $stDBike.s2 + $stBatumae.s2
$bikeTotDiff = $bikeTotCurr - $bikeTotPrev
$bikeTotPct  = ($bikeTotDiff / [math]::Max(1, $bikeTotPrev)) * 100.0
$bikeSoldSum = $stPasso.w2Sold + $stReit.w2Sold + $stDBike.w2Sold + $stBatumae.w2Sold
$bikeC2cSold = $stDBike.w2Sold + $stBatumae.w2Sold
$bikeC2cShare = ($bikeC2cSold / [math]::Max(1, $bikeSoldSum)) * 100.0
$bikeDealerShare = 100.0 - $bikeC2cShare
$bikeDBikeShare = ($stDBike.w2Sold / [math]::Max(1, $bikeSoldSum)) * 100.0
$bikeBatShare   = ($stBatumae.w2Sold / [math]::Max(1, $bikeSoldSum)) * 100.0

$bikeOver300Sum = [double]$endRowBike.파쏘_300cc이상 + [double]$endRowBike.라이트바겐_300cc이상 + [double]$endRowBike.당근_300cc이상 + [double]$endRowBike.바튜매_300cc이상
$bikeOver300Pct = ($bikeOver300Sum / [math]::Max(1, $bikeTotCurr)) * 100.0

$kcarP1 = 50.3; $kcarP2 = 14.8; $kcarP3 = 34.9
$kcarDomPct = ([double]$endRowC2c.케이카_국산 / [math]::Max(1, $stKcar.s2)) * 100.0
$kcarSuvPct = 39.2
if (Test-Path $c2cJsPath) {
    $jsRaw = Get-Content $c2cJsPath -Raw -Encoding UTF8
    $mPf = [regex]::Match($jsRaw, '"kcar":\s*\{[\s\S]{0,1200}?"priceBands":\s*\{\s*"1천만원 미만":\s*(\d+),\s*"1천~2천만원":\s*(\d+),\s*"2천~3천만원":\s*(\d+),\s*"3천~5천만원":\s*(\d+),\s*"5천만원 이상":\s*(\d+)')
    if ($mPf.Success) {
        $b1 = [double]$mPf.Groups[1].Value + [double]$mPf.Groups[2].Value
        $b2 = [double]$mPf.Groups[3].Value
        $b3 = [double]$mPf.Groups[4].Value + [double]$mPf.Groups[5].Value
        $bSum = [math]::Max(1.0, ($b1 + $b2 + $b3))
        $kcarP1 = [math]::Round(($b1 / $bSum) * 100.0, 1)
        $kcarP2 = [math]::Round(($b2 / $bSum) * 100.0, 1)
        $kcarP3 = [math]::Round(100.0 - $kcarP1 - $kcarP2, 1)
    }
}

$yyMMdd   = $endDate.ToString("yyMMdd")
$endMd    = $endDate.ToString("MM\/dd")
$prevMd   = $prevDateC2c.ToString("MM\/dd")
$w2StartMd = ([datetime]::ParseExact($c2cW2[0].일자, "yyyy-MM-dd", $null)).ToString("MM\/dd")
$weekOfMonth = [math]::Ceiling($endDate.Day / 7.0)
$weekLabel = ("{0}월 {1}주" -f $endDate.Month, $weekOfMonth)

$c2cStartMd  = ([datetime]::ParseExact($c2cTrendRows[0].일자, "yyyy-MM-dd", $null)).ToString("MM\/dd")
$bikeStartMd = ([datetime]::ParseExact($bikeTrendRows[0].일자, "yyyy-MM-dd", $null)).ToString("MM\/dd")
$dBikeFirstValidRow = ($bikeTrendRows | Where-Object { $_.'당근(최소치)_전체' -and [double]$_.'당근(최소치)_전체' -gt 0 })[0]
$dBikeStartMd = $(if ($dBikeFirstValidRow) { ([datetime]::ParseExact($dBikeFirstValidRow.일자, "yyyy-MM-dd", $null)).ToString("MM\/dd") } else { $bikeStartMd })

$serKcar    = ($c2cTrendRows | ForEach-Object { [int]$_.케이카직거래_전체 }) -join ","
$serDaangn  = ($c2cTrendRows | ForEach-Object { [int]$_.당근_전체 }) -join ","
$serEncar   = ($c2cTrendRows | ForEach-Object { [int]$_.엔카개인_전체 }) -join ","
$serKb      = ($c2cTrendRows | ForEach-Object { [int]$_.KB개인_전체 }) -join ","

$serPasso   = ($bikeTrendRows | ForEach-Object { [int]$_.파쏘_전체 }) -join ","
$serReit    = ($bikeTrendRows | ForEach-Object { [int]$_.라이트바겐_전체 }) -join ","
$serDBike   = ($bikeTrendRows | ForEach-Object { if ($_.'당근(최소치)_전체') { [int]$_.'당근(최소치)_전체' } else { 0 } }) -join ","
$serBatumae = ($bikeTrendRows | ForEach-Object { [int]$_.'바튜매_전체(30일활성)' }) -join ","

$kcarDirWord = $(if ($stKcar.diff -ge 0) { ("{0:0.0}% 증가" -f $stKcar.pct) } else { ("{0:0.0}% 조정" -f [math]::Abs($stKcar.pct)) })
$s1Title = ("직거래 금주 {0:0.00}만 대, 케이카는 전주 대비 {1}" -f ($c2cTotCurr / 10000.0), $kcarDirWord)
$s1Sub   = ("전주말({0}) 대비 케이카는 {1:N0}대, 엔카 개인은 {2:N0}대를 기록했습니다." -f $prevMd, $stKcar.s2, $stEncar.s2)
if ($stDaangn.diff -lt 0 -and $stKcar.diff -gt 0) {
    $s1Sub = ("당근이 소폭 조정({0:0.0}%)된 가운데 케이카({1:N0}대)와 엔카 개인({2:+0.0;-0.0;0.0}%)은 매물이 늘었습니다." -f $stDaangn.pct, $stKcar.s2, $stEncar.pct)
}
$s1Takeaway = ("케이카는 매물 순증세가 안정적이나, 주간 회전율({0:0.0}%)이 엔카({1:0.0}%)보다 낮아 판매 전환 가속이 필요합니다." -f $stKcar.w2Turn, $stEncar.w2Turn)

if ($stKcar.w2SoldAvg -lt $stKcar.w1SoldAvg -and $stEncar.w2SoldAvg -lt $stEncar.w1SoldAvg) {
    $s2Title = "케이카·엔카는 재고 우상향, 일평균 판매는 4개사 모두 둔화"
    $s2Sub = ("업체별 일별 추이 기준, 케이카는 {0:N0}대({1:+0.0;-0.0;0.0}%)를 기록하며 재고 순증을 이어갔습니다." -f $stKcar.s2, $stKcar.pct)
    $s2Takeaway = "비수기 판매 둔화 구간에 진입해, 케이카 강세 차종인 중고가 SUV·전기차의 가격 경쟁력 관리가 중요합니다."
} elseif ($stKcar.w2SoldAvg -gt $stKcar.w1SoldAvg -and $stEncar.w2SoldAvg -gt $stEncar.w1SoldAvg) {
    $s2Title = "전주 대비 유입·판매 동반 회복, 케이카는 재고·회전율 동시 개선"
    $s2Sub = ("케이카 일평균 판매가 {0:0.0}대에서 {1:0.0}대로 늘었고, 당근·엔카 개인도 거래량이 반등했습니다." -f $stKcar.w1SoldAvg, $stKcar.w2SoldAvg)
    $s2Takeaway = ("케이카 주간 판매({0:N0}건)와 회전율({1:0.0}%)이 전주보다 개선됐으며, 신규 유입 확대 추세를 이어가야 합니다." -f $stKcar.w2Sold, $stKcar.w2Turn)
} else {
    $s2Title = "케이카·엔카는 재고 우상향, 업체별 주간 판매 속도 차별화"
    $s2Sub = ("케이카는 {0:N0}대({1:+0.0;-0.0;0.0}%)로 늘었고, 일평균 판매는 {2:0.0}→{3:0.0}대를 기록했습니다." -f $stKcar.s2, $stKcar.pct, $stKcar.w1SoldAvg, $stKcar.w2SoldAvg)
    $s2Takeaway = "업체별 유입·소진 흐름이 차별화되고 있어, 케이카 주력인 중고가 SUV·전기차 전환 관리가 중요합니다."
}

$s3Title = ("바이크 금주 {0:0.00}만 대, 주간 판매 {1:0}%가 당근·바튜매에 집중" -f ($bikeTotCurr / 10000.0), $bikeC2cShare)
$s3Sub   = "파쏘·라이트바겐은 재고가 늘었고, 바튜매는 시즌오프 영향으로 활성 매물이 소폭 줄었습니다."
if ($stBatumae.diff -lt 0) {
    $s3Sub = ("파쏘·라이트바겐은 재고가 늘었고, 바튜매는 시즌오프 영향으로 활성 매물이 {0:0.0}% 줄었습니다." -f [math]::Abs($stBatumae.pct))
}
$s3Takeaway = ("상사 플랫폼(파쏘 회전율 {0:0.0}%)은 재고가 쌓이는 반면, 당근({1:0.0}%)·바튜매({2:0.0}%) 직거래만 빠르게 소진됩니다." -f $stPasso.w2Turn, $stDBike.w2Turn, $stBatumae.w2Turn)

$s4Title = ("당근 일평균 판매 {0:N0}대, 라이트바겐·파쏘·바튜매 주간 모멘텀 비교" -f $stDBike.w2SoldAvg)
if ($stDBike.w2SoldAvg -gt ($stDBike.w1SoldAvg * 1.5)) {
    $s4Title = "당근은 주간 판매 2배 급증, 파쏘·바튜매는 거래 둔화"
}
$s4Sub = "라이트바겐은 완만한 재고 순증이 이어졌고, 당근은 주 후반 대량 유입·소진으로 거래를 주도했습니다."
$s4Takeaway = "동절기에도 당근·라이트바겐 실수요는 견조하며, 케이카는 성수기 전 300cc 이상 검증 모델을 검토할 시점입니다."

$template = @'
<!DOCTYPE html>
<html lang="ko">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>중고차 직거래 & 바이크 위클리 경쟁사 트래킹 보고서 ({{YYMMDD}})</title>
  <link rel="stylesheet" href="https://cdn.jsdelivr.net/gh/orioncactus/pretendard@v1.3.9/dist/web/static/pretendard.min.css" />
  <script src="./pptxgen.bundle.js"></script>
  <script>
    if (typeof PptxGenJS === 'undefined') {
      document.write('<scr' + 'ipt src="https://cdn.jsdelivr.net/npm/pptxgenjs@3.12.0/dist/pptxgen.bundle.js"><\/scr' + 'ipt>');
    }
  </script>
  <style>
    :root {
      --purple: #432078;
      --kcar-red: #B70F28;
      --black: #111113;
      --charcoal: #27272A;
      --dark-bar: #52525B;
      --gray-text: #6B7280;
      --prior-line: #9CA3AF;
      --muted: #82868E;
      --card-gray: #F4F4F6;
      --bar-light: #DCDCE1;
      --line: #E5E7EB;
      --line-head: #D1D5DB;
    }

    * { box-sizing: border-box; margin: 0; padding: 0; }

    body {
      font-family: 'Pretendard Variable', 'Pretendard', '맑은 고딕', sans-serif;
      background: #27272A;
      color: var(--black);
      padding: 76px 16px 56px;
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 28px;
      -webkit-font-smoothing: antialiased;
    }

    .toolbar {
      position: fixed;
      top: 0; left: 0; right: 0;
      z-index: 999;
      background: #18181B;
      border-bottom: 1px solid #3F3F46;
      padding: 10px 24px;
      display: flex;
      justify-content: center;
      box-shadow: 0 4px 20px rgba(0,0,0,0.4);
    }
    .toolbar-inner {
      max-width: 1280px;
      width: 100%;
      display: flex;
      justify-content: space-between;
      align-items: center;
      gap: 12px;
      flex-wrap: wrap;
    }
    .tb-left { display: flex; align-items: center; gap: 10px; }
    .tb-badge {
      background: #432078;
      color: #fff;
      font-size: 11px;
      font-weight: 800;
      padding: 3px 8px;
      border-radius: 4px;
    }
    .toolbar-title { font-size: 13px; font-weight: 700; color: #F4F4F6; }
    .save-status {
      font-size: 11.5px;
      color: #A1A1AA;
      background: #27272A;
      padding: 3px 9px;
      border-radius: 99px;
    }
    .tb-actions { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }
    .btn {
      border: 1px solid #52525B;
      background: #27272A;
      color: #F4F4F6;
      padding: 7px 11px;
      border-radius: 6px;
      font-family: inherit;
      font-size: 12px;
      font-weight: 700;
      cursor: pointer;
      transition: all 0.12s;
      text-decoration: none;
      display: inline-flex;
      align-items: center;
      gap: 4px;
    }
    .btn:hover { background: #3F3F46; }
    .btn-nav {
      background: #1E293B;
      border-color: #475569;
      color: #E2E8F0;
    }
    .btn-nav:hover { background: #334155; color: #FFFFFF; }
    .btn-ppt {
      background: #B70F28;
      border-color: #B70F28;
      color: #FFFFFF;
      padding: 7px 16px;
      font-size: 12.5px;
      box-shadow: 0 2px 10px rgba(183, 15, 40, 0.45);
    }
    .btn-ppt:hover { background: #9D0A2E; }

    body.edit-guide [contenteditable="true"] {
      border-radius: 3px;
      transition: background 0.12s, outline 0.12s;
    }
    body.edit-guide [contenteditable="true"]:hover {
      outline: 1px dashed rgba(67, 32, 120, 0.45);
      background: rgba(67, 32, 120, 0.03);
      cursor: text;
    }
    [contenteditable="true"]:focus {
      outline: 2px solid #432078 !important;
      background: #FAF5FF !important;
      color: inherit;
    }
    .prop-seg[contenteditable="true"]:focus {
      background: rgba(0, 0, 0, 0.25) !important;
      outline: 2px solid #FBBF24 !important;
    }

    .slide {
      width: 1024px;
      height: 768px;
      background: #FFFFFF;
      padding: 26px 51px 24px;
      box-shadow: 0 12px 36px rgba(0, 0, 0, 0.35);
      display: flex;
      flex-direction: column;
      justify-content: space-between;
      position: relative;
    }

    .top-meta-row {
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-size: 12px;
      font-weight: 700;
    }
    .eyebrow { color: var(--purple); }
    .brand-tag { color: var(--gray-text); }
    .brand-tag strong { color: var(--kcar-red); margin-right: 4px; font-weight: 800; }

    .header-area { display: flex; flex-direction: column; gap: 6px; margin-top: -6px; }
    .slide-title { font-size: 29px; font-weight: 800; color: var(--black); letter-spacing: -0.03em; }
    .slide-sub { font-size: 15.2px; font-weight: 700; color: var(--charcoal); letter-spacing: -0.02em; }

    .kpi-row {
      display: grid;
      grid-template-columns: 444px 1fr;
      gap: 40px;
      align-items: stretch;
    }
    .hero-card {
      background: var(--card-gray);
      border-left: 5px solid var(--purple);
      padding: 16px 24px;
      display: flex;
      flex-direction: column;
      justify-content: center;
      gap: 5px;
    }
    .hero-label { font-size: 14px; font-weight: 800; color: var(--black); }
    .hero-num { font-size: 45px; font-weight: 800; color: var(--purple); line-height: 1.08; letter-spacing: -0.03em; }
    .hero-sub { font-size: 14px; font-weight: 700; color: var(--black); }
    .hero-cap { font-size: 12px; color: var(--gray-text); }

    .side-kpis { display: flex; flex-direction: column; justify-content: space-between; }
    .side-kpi { display: flex; flex-direction: column; gap: 2px; }
    .side-label { font-size: 12.8px; color: var(--gray-text); font-weight: 600; }
    .side-num { font-size: 29px; font-weight: 800; color: var(--black); letter-spacing: -0.025em; }
    .side-cap { font-size: 12.2px; color: var(--gray-text); }
    .side-divider { height: 1px; background: var(--line); margin: 8px 0; }

    table.clean-table {
      width: 100%;
      border-collapse: collapse;
      font-variant-numeric: tabular-nums;
      font-size: 13.6px;
    }
    table.clean-table th, table.clean-table td {
      padding: 10px 8px;
      text-align: right;
      border-bottom: 1px solid var(--line);
      white-space: nowrap;
    }
    table.clean-table.bike th, table.clean-table.bike td { padding: 8.5px 8px; }
    table.clean-table th {
      font-size: 12px;
      font-weight: 700;
      color: var(--gray-text);
      border-bottom: 1.5px solid var(--line-head);
    }
    table.clean-table th:first-child, table.clean-table td:first-child { text-align: left; padding-left: 10px; font-weight: 700; }
    table.clean-table th:last-child, table.clean-table td:last-child { padding-right: 10px; }
    table.clean-table tr.hl-row td { background: var(--card-gray); font-weight: 800; }
    .num-bold { font-weight: 800; color: var(--black); }
    .purple { font-weight: 800; color: var(--purple); }

    .bar-block { display: flex; flex-direction: column; gap: 6px; }
    .bar-caption { font-size: 12px; color: var(--gray-text); font-weight: 500; }
    .prop-bar { display: flex; width: 100%; height: 31px; font-size: 12.8px; font-weight: 700; }
    .prop-seg { display: flex; align-items: center; justify-content: center; }

    .chart-legend {
      display: flex;
      justify-content: flex-end;
      gap: 16px;
      font-size: 11.5px;
      margin-bottom: -8px;
      color: var(--gray-text);
    }
    .lg-line { display: inline-block; width: 18px; height: 3px; vertical-align: middle; margin-right: 5px; }
    .trend-grid {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 18px 24px;
    }
    .trend-card {
      background: var(--card-gray);
      padding: 12px 16px;
      display: flex;
      flex-direction: column;
      gap: 8px;
    }
    .trend-card.focal { border-left: 5px solid var(--purple); }
    .tc-head { display: flex; justify-content: space-between; align-items: center; }
    .tc-name { font-size: 14.5px; font-weight: 800; color: var(--black); }
    .tc-wow { font-size: 13.8px; font-weight: 800; color: var(--purple); }
    .tc-wow.neg { color: var(--dark-bar); }
    .tc-plot {
      background: #fff;
      border: 1px solid var(--line);
      height: 136px;
      width: 100%;
    }
    .tc-foot { font-size: 11.4px; color: var(--charcoal); letter-spacing: -0.02em; }

    .summary-strip { font-size: 12.5px; font-weight: 700; color: var(--charcoal); }

    .takeaway-pill {
      background: var(--card-gray);
      border-radius: 8px;
      height: 44px;
      display: flex;
      align-items: center;
      justify-content: center;
      font-size: 14.2px;
      font-weight: 800;
      color: var(--purple);
      letter-spacing: -0.02em;
      padding: 0 14px;
      text-align: center;
    }

    .footer {
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-size: 10.8px;
      color: var(--muted);
    }
    .page-num { font-size: 11.5px; color: var(--gray-text); font-weight: 600; }

    @media print {
      @page { size: 254mm 190.5mm; margin: 0; }
      body { background: #fff; padding: 0; gap: 0; }
      .toolbar { display: none !important; }
      [contenteditable="true"] { outline: none !important; background: transparent !important; }
      .slide { width: 254mm; height: 190.5mm; box-shadow: none; page-break-after: always; }
    }
  </style>
</head>
<body class="edit-guide" data-report-id="weekly_{{YYMMDD}}">

  <div class="toolbar">
    <div class="toolbar-inner">
      <div class="tb-left">
        <span class="tb-badge">직접 편집 모드</span>
        <span class="toolbar-title">문구·숫자 클릭 수정 · PPT 변환 ({{WEEK_LABEL}} · {{END_MD}} 마감)</span>
        <span class="save-status" id="saveStatus">자동 임시저장 대기</span>
      </div>
      <div class="tb-actions">
        <span class="suite-switch-bar" style="display:inline-flex;gap:6px;margin-right:2px;">
          <a href="https://jisukim-pokju82.github.io/c2c-car-trend-tracker/competitor_trend.html" class="btn btn-nav">🚗 직거래 현황</a>
          <a href="https://jisukim-pokju82.github.io/c2c-bike-trend-tracker/" class="btn btn-nav">🏍️ 바이크 현황</a>
        </span>
        <button type="button" class="btn" onclick="resetEdits()">🔄 원본 초기화</button>
        <button type="button" class="btn" onclick="downloadEditedHtml()">💾 수정 HTML 저장</button>
        <button type="button" class="btn" onclick="window.print()">🖨️ PDF 인쇄</button>
        <button type="button" class="btn btn-ppt" id="btnExportPpt" onclick="exportToPptx()">📥 PPT(.pptx)로 저장</button>
      </div>
    </div>
  </div>

  <!-- SLIDE 1 -->
  <section class="slide" id="slide1">
    <div class="top-meta-row">
      <span class="eyebrow" contenteditable="true" spellcheck="false" data-key="s1_eyebrow">중고차 직거래 위클리  |  주간 실적 요약</span>
      <span class="brand-tag" contenteditable="true" spellcheck="false" data-key="s1_brand"><strong>K Car</strong> 위클리 경쟁사 트래킹 ({{WEEK_LABEL}})</span>
    </div>
    <div class="header-area">
      <h1 class="slide-title" contenteditable="true" spellcheck="false" data-key="s1_title">{{S1_TITLE}}</h1>
      <p class="slide-sub" contenteditable="true" spellcheck="false" data-key="s1_sub">{{S1_SUB}}</p>
    </div>
    <div class="kpi-row">
      <div class="hero-card">
        <div class="hero-label" contenteditable="true" spellcheck="false" data-key="s1_h_lbl">케이카 안심직거래 금주말 재고 ({{END_MD}})</div>
        <div class="hero-num" contenteditable="true" spellcheck="false" data-key="s1_h_num">{{S1_H_NUM}}</div>
        <div class="hero-sub" contenteditable="true" spellcheck="false" data-key="s1_h_sub">{{S1_H_SUB}}</div>
        <div class="hero-cap" contenteditable="true" spellcheck="false" data-key="s1_h_cap">{{S1_H_CAP}}</div>
      </div>
      <div class="side-kpis">
        <div class="side-kpi">
          <div class="side-label" contenteditable="true" spellcheck="false" data-key="s1_k1_lbl">4대 플랫폼 합산 재고 ({{END_MD}})</div>
          <div class="side-num" contenteditable="true" spellcheck="false" data-key="s1_k1_num">{{S1_K1_NUM}}</div>
          <div class="side-cap" contenteditable="true" spellcheck="false" data-key="s1_k1_cap">{{S1_K1_CAP}}</div>
        </div>
        <div class="side-divider"></div>
        <div class="side-kpi">
          <div class="side-label" contenteditable="true" spellcheck="false" data-key="s1_k2_lbl">금주 4개사 합산 판매량 ({{W2_START_MD}}~{{END_MD}})</div>
          <div class="side-num" contenteditable="true" spellcheck="false" data-key="s1_k2_num">{{S1_K2_NUM}}</div>
          <div class="side-cap" contenteditable="true" spellcheck="false" data-key="s1_k2_cap">{{S1_K2_CAP}}</div>
        </div>
      </div>
    </div>
    <table class="clean-table" id="tableS1">
      <thead>
        <tr>
          <th style="width:20%;" contenteditable="true" spellcheck="false">플랫폼</th>
          <th style="width:14%;" contenteditable="true" spellcheck="false">전주말 ({{PREV_MD}})</th>
          <th style="width:14%;" contenteditable="true" spellcheck="false">금주말 ({{END_MD}})</th>
          <th style="width:17%;" contenteditable="true" spellcheck="false">전주 대비 증감</th>
          <th style="width:17%;" contenteditable="true" spellcheck="false">금주 신규 / 판매</th>
          <th style="width:18%;" contenteditable="true" spellcheck="false">주간 회전율 · 평균가</th>
        </tr>
      </thead>
      <tbody>
        <tr>
          <td contenteditable="true" spellcheck="false">당근중고차 (추정)</td>
          <td contenteditable="true" spellcheck="false">{{T1_R1_C2}}</td>
          <td class="num-bold" contenteditable="true" spellcheck="false">{{T1_R1_C3}}</td>
          <td class="{{T1_R1_CLS}}" contenteditable="true" spellcheck="false">{{T1_R1_C4}}</td>
          <td contenteditable="true" spellcheck="false">{{T1_R1_C5}}</td>
          <td contenteditable="true" spellcheck="false">{{T1_R1_C6}}</td>
        </tr>
        <tr>
          <td contenteditable="true" spellcheck="false">엔카닷컴 (개인)</td>
          <td contenteditable="true" spellcheck="false">{{T1_R2_C2}}</td>
          <td class="num-bold" contenteditable="true" spellcheck="false">{{T1_R2_C3}}</td>
          <td class="{{T1_R2_CLS}}" contenteditable="true" spellcheck="false">{{T1_R2_C4}}</td>
          <td contenteditable="true" spellcheck="false">{{T1_R2_C5}}</td>
          <td contenteditable="true" spellcheck="false">{{T1_R2_C6}}</td>
        </tr>
        <tr class="hl-row" data-hl="true">
          <td contenteditable="true" spellcheck="false">케이카 (안심직거래)</td>
          <td contenteditable="true" spellcheck="false">{{T1_R3_C2}}</td>
          <td class="purple" contenteditable="true" spellcheck="false">{{T1_R3_C3}}</td>
          <td class="purple" contenteditable="true" spellcheck="false">{{T1_R3_C4}}</td>
          <td contenteditable="true" spellcheck="false">{{T1_R3_C5}}</td>
          <td contenteditable="true" spellcheck="false">{{T1_R3_C6}}</td>
        </tr>
        <tr>
          <td contenteditable="true" spellcheck="false">KB차차차 (개인)</td>
          <td contenteditable="true" spellcheck="false">{{T1_R4_C2}}</td>
          <td class="num-bold" contenteditable="true" spellcheck="false">{{T1_R4_C3}}</td>
          <td class="{{T1_R4_CLS}}" contenteditable="true" spellcheck="false">{{T1_R4_C4}}</td>
          <td contenteditable="true" spellcheck="false">{{T1_R4_C5}}</td>
          <td contenteditable="true" spellcheck="false">{{T1_R4_C6}}</td>
        </tr>
      </tbody>
    </table>
    <div class="bar-block">
      <div class="bar-caption" contenteditable="true" spellcheck="false" data-key="s1_bar_cap">{{S1_BAR_CAP}}</div>
      <div class="prop-bar" id="barS1">
        <div class="prop-seg" data-pct="{{KCAR_P1}}" data-bg="52525B" data-fg="FFFFFF" style="width:{{KCAR_P1}}%;background:var(--dark-bar);color:#fff;" contenteditable="true" spellcheck="false">2천만 미만 {{KCAR_P1}}%</div>
        <div class="prop-seg" data-pct="{{KCAR_P2}}" data-bg="432078" data-fg="FFFFFF" style="width:{{KCAR_P2}}%;background:var(--purple);color:#fff;" contenteditable="true" spellcheck="false">2~3천만 {{KCAR_P2}}%</div>
        <div class="prop-seg" data-pct="{{KCAR_P3}}" data-bg="DCDCE1" data-fg="111113" style="width:{{KCAR_P3}}%;background:var(--bar-light);color:var(--black);" contenteditable="true" spellcheck="false">3천만 이상 {{KCAR_P3}}%</div>
      </div>
    </div>
    <div class="takeaway-pill" contenteditable="true" spellcheck="false" data-key="s1_pill">{{S1_PILL}}</div>
    <div class="footer">
      <span contenteditable="true" spellcheck="false" data-key="s1_foot">자료: 4대 중고차 플랫폼 일별 트래커 (전주말 {{PREV_MD}} vs 금주말 {{END_MD}}, 금주 실적은 {{W2_START_MD}}~{{END_MD}} 합산 기준)</span>
      <span class="page-num" contenteditable="true" spellcheck="false" data-key="s1_pg">01 / 04</span>
    </div>
  </section>

  <!-- SLIDE 2 -->
  <section class="slide" id="slide2">
    <div class="top-meta-row">
      <span class="eyebrow" contenteditable="true" spellcheck="false" data-key="s2_eyebrow">중고차 직거래 위클리  |  업체별 트렌드</span>
      <span class="brand-tag" contenteditable="true" spellcheck="false" data-key="s2_brand"><strong>K Car</strong> 위클리 경쟁사 트래킹 ({{WEEK_LABEL}})</span>
    </div>
    <div class="header-area">
      <h1 class="slide-title" contenteditable="true" spellcheck="false" data-key="s2_title">{{S2_TITLE}}</h1>
      <p class="slide-sub" contenteditable="true" spellcheck="false" data-key="s2_sub">{{S2_SUB}}</p>
    </div>
    <div class="chart-legend">
      <span><i class="lg-line" style="background:var(--prior-line);"></i>전주 추이</span>
      <span style="color:var(--purple);font-weight:700;"><i class="lg-line" style="background:var(--purple);"></i>금주 추이</span>
    </div>
    <div class="trend-grid" id="gridS2">
      <div class="trend-card focal" data-focal="true">
        <div class="tc-head">
          <span class="tc-name" contenteditable="true" spellcheck="false" data-key="s2_c1_name">케이카 (안심직거래)</span>
          <span class="tc-wow {{S2_C1_NEG}}" contenteditable="true" spellcheck="false" data-key="s2_c1_wow">{{S2_C1_WOW}}</span>
        </div>
        <svg class="tc-plot" data-series="{{SER_KCAR}}" data-split="{{C2C_SPLIT}}" data-start="{{C2C_START_MD}}" data-mid="{{PREV_MD}}(전주)" data-end="{{END_MD}}(금주)"></svg>
        <div class="tc-foot" contenteditable="true" spellcheck="false" data-key="s2_c1_foot">{{S2_C1_FOOT}}</div>
      </div>
      <div class="trend-card" data-focal="false">
        <div class="tc-head">
          <span class="tc-name" contenteditable="true" spellcheck="false" data-key="s2_c2_name">당근중고차 (추정)</span>
          <span class="tc-wow {{S2_C2_NEG}}" contenteditable="true" spellcheck="false" data-key="s2_c2_wow">{{S2_C2_WOW}}</span>
        </div>
        <svg class="tc-plot" data-series="{{SER_DAANGN}}" data-split="{{C2C_SPLIT}}" data-start="{{C2C_START_MD}}" data-mid="{{PREV_MD}}(전주)" data-end="{{END_MD}}(금주)"></svg>
        <div class="tc-foot" contenteditable="true" spellcheck="false" data-key="s2_c2_foot">{{S2_C2_FOOT}}</div>
      </div>
      <div class="trend-card" data-focal="false">
        <div class="tc-head">
          <span class="tc-name" contenteditable="true" spellcheck="false" data-key="s2_c3_name">엔카닷컴 (개인)</span>
          <span class="tc-wow {{S2_C3_NEG}}" contenteditable="true" spellcheck="false" data-key="s2_c3_wow">{{S2_C3_WOW}}</span>
        </div>
        <svg class="tc-plot" data-series="{{SER_ENCAR}}" data-split="{{C2C_SPLIT}}" data-start="{{C2C_START_MD}}" data-mid="{{PREV_MD}}(전주)" data-end="{{END_MD}}(금주)"></svg>
        <div class="tc-foot" contenteditable="true" spellcheck="false" data-key="s2_c3_foot">{{S2_C3_FOOT}}</div>
      </div>
      <div class="trend-card" data-focal="false">
        <div class="tc-head">
          <span class="tc-name" contenteditable="true" spellcheck="false" data-key="s2_c4_name">KB차차차 (개인)</span>
          <span class="tc-wow {{S2_C4_NEG}}" contenteditable="true" spellcheck="false" data-key="s2_c4_wow">{{S2_C4_WOW}}</span>
        </div>
        <svg class="tc-plot" data-series="{{SER_KB}}" data-split="{{C2C_SPLIT}}" data-start="{{C2C_START_MD}}" data-mid="{{PREV_MD}}(전주)" data-end="{{END_MD}}(금주)"></svg>
        <div class="tc-foot" contenteditable="true" spellcheck="false" data-key="s2_c4_foot">{{S2_C4_FOOT}}</div>
      </div>
    </div>
    <div class="summary-strip" contenteditable="true" spellcheck="false" data-key="s2_strip">{{S2_STRIP}}</div>
    <div class="takeaway-pill" contenteditable="true" spellcheck="false" data-key="s2_pill">{{S2_PILL}}</div>
    <div class="footer">
      <span contenteditable="true" spellcheck="false" data-key="s2_foot">자료: 업체별 일별 등록대수 추이 (회색선: 전주 ~{{PREV_MD}}, 보라색선: 금주 {{PREV_MD}}~{{END_MD}} · 하단은 전주→금주 일평균 비교)</span>
      <span class="page-num" contenteditable="true" spellcheck="false" data-key="s2_pg">02 / 04</span>
    </div>
  </section>

  <!-- SLIDE 3 -->
  <section class="slide" id="slide3">
    <div class="top-meta-row">
      <span class="eyebrow" contenteditable="true" spellcheck="false" data-key="s3_eyebrow">오토바이(바이크) 위클리  |  주간 실적 요약</span>
      <span class="brand-tag" contenteditable="true" spellcheck="false" data-key="s3_brand"><strong>K Car</strong> 위클리 경쟁사 트래킹 ({{WEEK_LABEL}})</span>
    </div>
    <div class="header-area">
      <h1 class="slide-title" contenteditable="true" spellcheck="false" data-key="s3_title">{{S3_TITLE}}</h1>
      <p class="slide-sub" contenteditable="true" spellcheck="false" data-key="s3_sub">{{S3_SUB}}</p>
    </div>
    <div class="kpi-row">
      <div class="hero-card">
        <div class="hero-label" contenteditable="true" spellcheck="false" data-key="s3_h_lbl">금주 4개사 합산 판매 중 C2C 직거래 비중</div>
        <div class="hero-num" contenteditable="true" spellcheck="false" data-key="s3_h_num">{{S3_H_NUM}}</div>
        <div class="hero-sub" contenteditable="true" spellcheck="false" data-key="s3_h_sub">{{S3_H_SUB}}</div>
        <div class="hero-cap" contenteditable="true" spellcheck="false" data-key="s3_h_cap">{{S3_H_CAP}}</div>
      </div>
      <div class="side-kpis">
        <div class="side-kpi">
          <div class="side-label" contenteditable="true" spellcheck="false" data-key="s3_k1_lbl">4대 플랫폼 합산 재고 ({{END_MD}})</div>
          <div class="side-num" contenteditable="true" spellcheck="false" data-key="s3_k1_num">{{S3_K1_NUM}}</div>
          <div class="side-cap" contenteditable="true" spellcheck="false" data-key="s3_k1_cap">{{S3_K1_CAP}}</div>
        </div>
        <div class="side-divider"></div>
        <div class="side-kpi">
          <div class="side-label" contenteditable="true" spellcheck="false" data-key="s3_k2_lbl">300cc 이상 고배기량 매물 비중 ({{END_MD}})</div>
          <div class="side-num" contenteditable="true" spellcheck="false" data-key="s3_k2_num">{{S3_K2_NUM}}</div>
          <div class="side-cap" contenteditable="true" spellcheck="false" data-key="s3_k2_cap">{{S3_K2_CAP}}</div>
        </div>
      </div>
    </div>
    <table class="clean-table bike" id="tableS3">
      <thead>
        <tr>
          <th style="width:19%;" contenteditable="true" spellcheck="false">플랫폼</th>
          <th style="width:14%;" contenteditable="true" spellcheck="false">전주말 ({{PREV_MD}})</th>
          <th style="width:14%;" contenteditable="true" spellcheck="false">금주말 ({{END_MD}})</th>
          <th style="width:17%;" contenteditable="true" spellcheck="false">전주 대비 증감</th>
          <th style="width:18%;" contenteditable="true" spellcheck="false">금주 신규 / 판매</th>
          <th style="width:18%;" contenteditable="true" spellcheck="false">주간 회전율 · 평균가</th>
        </tr>
      </thead>
      <tbody>
        <tr>
          <td contenteditable="true" spellcheck="false">파쏘 바이크</td>
          <td contenteditable="true" spellcheck="false">{{T3_R1_C2}}</td>
          <td class="num-bold" contenteditable="true" spellcheck="false">{{T3_R1_C3}}</td>
          <td class="{{T3_R1_CLS}}" contenteditable="true" spellcheck="false">{{T3_R1_C4}}</td>
          <td contenteditable="true" spellcheck="false">{{T3_R1_C5}}</td>
          <td contenteditable="true" spellcheck="false">{{T3_R1_C6}}</td>
        </tr>
        <tr>
          <td contenteditable="true" spellcheck="false">라이트바겐</td>
          <td contenteditable="true" spellcheck="false">{{T3_R2_C2}}</td>
          <td class="num-bold" contenteditable="true" spellcheck="false">{{T3_R2_C3}}</td>
          <td class="{{T3_R2_CLS}}" contenteditable="true" spellcheck="false">{{T3_R2_C4}}</td>
          <td contenteditable="true" spellcheck="false">{{T3_R2_C5}}</td>
          <td contenteditable="true" spellcheck="false">{{T3_R2_C6}}</td>
        </tr>
        <tr>
          <td contenteditable="true" spellcheck="false">당근 바이크*</td>
          <td contenteditable="true" spellcheck="false">{{T3_R3_C2}}</td>
          <td class="num-bold" contenteditable="true" spellcheck="false">{{T3_R3_C3}}</td>
          <td class="{{T3_R3_CLS}}" contenteditable="true" spellcheck="false">{{T3_R3_C4}}</td>
          <td contenteditable="true" spellcheck="false">{{T3_R3_C5}}</td>
          <td class="purple" contenteditable="true" spellcheck="false">{{T3_R3_C6}}</td>
        </tr>
        <tr>
          <td contenteditable="true" spellcheck="false">바튜매 (30일)</td>
          <td contenteditable="true" spellcheck="false">{{T3_R4_C2}}</td>
          <td class="num-bold" contenteditable="true" spellcheck="false">{{T3_R4_C3}}</td>
          <td class="{{T3_R4_CLS}}" contenteditable="true" spellcheck="false">{{T3_R4_C4}}</td>
          <td contenteditable="true" spellcheck="false">{{T3_R4_C5}}</td>
          <td class="purple" contenteditable="true" spellcheck="false">{{T3_R4_C6}}</td>
        </tr>
        <tr class="hl-row" data-hl="true">
          <td contenteditable="true" spellcheck="false">케이카 (비교군)</td>
          <td contenteditable="true" spellcheck="false">-</td>
          <td contenteditable="true" spellcheck="false">-</td>
          <td contenteditable="true" spellcheck="false">-</td>
          <td contenteditable="true" spellcheck="false">-</td>
          <td contenteditable="true" spellcheck="false">미운영 (진입 검토)</td>
        </tr>
      </tbody>
    </table>
    <div class="bar-block">
      <div class="bar-caption" contenteditable="true" spellcheck="false" data-key="s3_bar_cap">{{S3_BAR_CAP}}</div>
      <div class="prop-bar" id="barS3">
        <div class="prop-seg" data-pct="{{BIKE_C2C_P}}" data-bg="432078" data-fg="FFFFFF" style="width:{{BIKE_C2C_P}}%;background:var(--purple);color:#fff;" contenteditable="true" spellcheck="false">{{S3_SEG1}}</div>
        <div class="prop-seg" data-pct="{{BIKE_DLR_P}}" data-bg="DCDCE1" data-fg="111113" style="width:{{BIKE_DLR_P}}%;background:var(--bar-light);color:var(--black);" contenteditable="true" spellcheck="false">{{S3_SEG2}}</div>
      </div>
    </div>
    <div class="takeaway-pill" contenteditable="true" spellcheck="false" data-key="s3_pill">{{S3_PILL}}</div>
    <div class="footer">
      <span contenteditable="true" spellcheck="false" data-key="s3_foot">자료: 5대 오토바이 플랫폼 일별 트래커 (전주말 {{PREV_MD}} vs 금주말 {{END_MD}}, 금주 실적은 {{W2_START_MD}}~{{END_MD}} 합산 · *당근 최소치)</span>
      <span class="page-num" contenteditable="true" spellcheck="false" data-key="s3_pg">03 / 04</span>
    </div>
  </section>

  <!-- SLIDE 4 -->
  <section class="slide" id="slide4">
    <div class="top-meta-row">
      <span class="eyebrow" contenteditable="true" spellcheck="false" data-key="s4_eyebrow">오토바이(바이크) 위클리  |  업체별 트렌드</span>
      <span class="brand-tag" contenteditable="true" spellcheck="false" data-key="s4_brand"><strong>K Car</strong> 위클리 경쟁사 트래킹 ({{WEEK_LABEL}})</span>
    </div>
    <div class="header-area">
      <h1 class="slide-title" contenteditable="true" spellcheck="false" data-key="s4_title">{{S4_TITLE}}</h1>
      <p class="slide-sub" contenteditable="true" spellcheck="false" data-key="s4_sub">{{S4_SUB}}</p>
    </div>
    <div class="chart-legend">
      <span><i class="lg-line" style="background:var(--prior-line);"></i>전주 추이</span>
      <span style="color:var(--purple);font-weight:700;"><i class="lg-line" style="background:var(--purple);"></i>금주 추이</span>
    </div>
    <div class="trend-grid" id="gridS4">
      <div class="trend-card" data-focal="false">
        <div class="tc-head">
          <span class="tc-name" contenteditable="true" spellcheck="false" data-key="s4_c1_name">파쏘 바이크 (상사 위주)</span>
          <span class="tc-wow {{S4_C1_NEG}}" contenteditable="true" spellcheck="false" data-key="s4_c1_wow">{{S4_C1_WOW}}</span>
        </div>
        <svg class="tc-plot" data-series="{{SER_PASSO}}" data-split="{{BIKE_SPLIT}}" data-start="{{BIKE_START_MD}}" data-mid="{{PREV_MD}}(전주)" data-end="{{END_MD}}(금주)"></svg>
        <div class="tc-foot" contenteditable="true" spellcheck="false" data-key="s4_c1_foot">{{S4_C1_FOOT}}</div>
      </div>
      <div class="trend-card" data-focal="false">
        <div class="tc-head">
          <span class="tc-name" contenteditable="true" spellcheck="false" data-key="s4_c2_name">라이트바겐 (정찰가 개인)</span>
          <span class="tc-wow {{S4_C2_NEG}}" contenteditable="true" spellcheck="false" data-key="s4_c2_wow">{{S4_C2_WOW}}</span>
        </div>
        <svg class="tc-plot" data-series="{{SER_REIT}}" data-split="{{BIKE_SPLIT}}" data-start="{{BIKE_START_MD}}" data-mid="{{PREV_MD}}(전주)" data-end="{{END_MD}}(금주)"></svg>
        <div class="tc-foot" contenteditable="true" spellcheck="false" data-key="s4_c2_foot">{{S4_C2_FOOT}}</div>
      </div>
      <div class="trend-card focal" data-focal="true">
        <div class="tc-head">
          <span class="tc-name" contenteditable="true" spellcheck="false" data-key="s4_c3_name">당근 바이크* (지역 직거래)</span>
          <span class="tc-wow {{S4_C3_NEG}}" contenteditable="true" spellcheck="false" data-key="s4_c3_wow">{{S4_C3_WOW}}</span>
        </div>
        <svg class="tc-plot" data-series="{{SER_DBIKE}}" data-split="{{BIKE_SPLIT}}" data-start="{{DBIKE_START_MD}}" data-mid="{{PREV_MD}}(전주)" data-end="{{END_MD}}(금주)"></svg>
        <div class="tc-foot" contenteditable="true" spellcheck="false" data-key="s4_c3_foot">{{S4_C3_FOOT}}</div>
      </div>
      <div class="trend-card" data-focal="false">
        <div class="tc-head">
          <span class="tc-name" contenteditable="true" spellcheck="false" data-key="s4_c4_name">바튜매 (30일 활성 카페)</span>
          <span class="tc-wow {{S4_C4_NEG}}" contenteditable="true" spellcheck="false" data-key="s4_c4_wow">{{S4_C4_WOW}}</span>
        </div>
        <svg class="tc-plot" data-series="{{SER_BATUMAE}}" data-split="{{BIKE_SPLIT}}" data-start="{{BIKE_START_MD}}" data-mid="{{PREV_MD}}(전주)" data-end="{{END_MD}}(금주)"></svg>
        <div class="tc-foot" contenteditable="true" spellcheck="false" data-key="s4_c4_foot">{{S4_C4_FOOT}}</div>
      </div>
    </div>
    <div class="summary-strip" contenteditable="true" spellcheck="false" data-key="s4_strip">{{S4_STRIP}}</div>
    <div class="takeaway-pill" contenteditable="true" spellcheck="false" data-key="s4_pill">{{S4_PILL}}</div>
    <div class="footer">
      <span contenteditable="true" spellcheck="false" data-key="s4_foot">자료: 업체별 일별 등록대수 추이 (회색선: 전주 ~{{PREV_MD}}, 보라색선: 금주 {{PREV_MD}}~{{END_MD}} · *당근은 필터 통과 최소치)</span>
      <span class="page-num" contenteditable="true" spellcheck="false" data-key="s4_pg">04 / 04</span>
    </div>
  </section>

  <script>
    const REPORT_ID = document.body.dataset.reportId || 'weekly_report';
    const STORAGE_KEY = 'kcar_weekly_edits_' + REPORT_ID;
    const FILE_TAG = '{{YYMMDD}}';

    function renderAllCharts() {
      document.querySelectorAll('svg.tc-plot').forEach(svg => {
        const vals = svg.dataset.series.split(',').map(Number);
        const friIdx = parseInt(svg.dataset.split || '4', 10);
        const startLabel = svg.dataset.start || '';
        const midLabel = svg.dataset.mid || '';
        const endLabel = svg.dataset.end || '';

        const W = 400, H = 136;
        svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
        const px = 26, py = 22, pw = W - 88, ph = 78;

        const valid = vals.map((v, i) => ({v, i})).filter(d => d.v > 0);
        const minV = Math.min(...valid.map(d => d.v));
        const maxV = Math.max(...valid.map(d => d.v));
        const span = (maxV - minV) || Math.max(1, maxV * 0.05);
        const getX = i => px + (i / Math.max(1, vals.length - 1)) * pw;
        const getY = v => py + ph - ((v - minV) / span) * ph;

        let html = '';
        [0, 0.5, 1].forEach(t => {
          const y = py + ph * t;
          html += `<line x1="${px}" y1="${y}" x2="${px+pw}" y2="${y}" stroke="#E5E7EB" stroke-width="1"/>`;
        });
        if (friIdx >= 0 && friIdx < vals.length) {
          const fx = getX(friIdx);
          html += `<line x1="${fx}" y1="10" x2="${fx}" y2="${py+ph+3}" stroke="#D1D5DB" stroke-width="1.2" stroke-dasharray="4,3"/>`;
        }

        for (let k = 0; k < valid.length - 1; k++) {
          const a = valid[k], b = valid[k+1];
          const isW2 = a.i >= friIdx;
          html += `<line x1="${getX(a.i)}" y1="${getY(a.v)}" x2="${getX(b.i)}" y2="${getY(b.v)}" stroke="${isW2 ? '#432078' : '#9CA3AF'}" stroke-width="${isW2 ? 3 : 2}" stroke-linecap="round"/>`;
        }

        const first = valid[0], last = valid[valid.length - 1];
        const fmt = n => n.toLocaleString();

        html += `<circle cx="${getX(first.i)}" cy="${getY(first.v)}" r="3.5" fill="#9CA3AF"/>`;
        const sy = getY(first.v) < py + 18 ? getY(first.v) + 15 : getY(first.v) - 8;
        html += `<text x="${getX(first.i)}" y="${sy}" font-size="11" fill="#6B7280" font-weight="600">${fmt(first.v)}</text>`;

        if (friIdx >= 0 && vals[friIdx] > 0) {
          const fx = getX(friIdx);
          html += `<circle cx="${fx}" cy="${getY(vals[friIdx])}" r="4" fill="#FFFFFF" stroke="#432078" stroke-width="2"/>`;
          const my = getY(vals[friIdx]) < py + 20 ? getY(vals[friIdx]) + 16 : getY(vals[friIdx]) - 9;
          html += `<rect x="${fx-22}" y="${my-10}" width="44" height="13" fill="#FFFFFF"/>`;
          html += `<text x="${fx}" y="${my}" font-size="11" fill="#52525B" font-weight="700" text-anchor="middle">${fmt(vals[friIdx])}</text>`;
          html += `<text x="${fx}" y="${py+ph+18}" font-size="10.5" fill="#6B7280" text-anchor="middle">${midLabel}</text>`;
        }

        html += `<circle cx="${getX(last.i)}" cy="${getY(last.v)}" r="4.5" fill="#432078"/>`;
        const ey = Math.max(18, Math.min(py + ph + 2, getY(last.v) + 4));
        html += `<text x="${getX(last.i) + 8}" y="${ey}" font-size="12" fill="#432078" font-weight="800">${fmt(last.v)}</text>`;

        html += `<text x="${getX(first.i)}" y="${py+ph+18}" font-size="10.5" fill="#6B7280">${startLabel}</text>`;
        html += `<text x="${getX(last.i)}" y="${py+ph+18}" font-size="10.5" fill="#432078" font-weight="700" text-anchor="middle">${endLabel}</text>`;

        svg.innerHTML = html;
      });
    }

    function initEditablePersistence() {
      const editables = document.querySelectorAll('[contenteditable="true"]');
      editables.forEach((el, idx) => {
        if (!el.dataset.editId) el.dataset.editId = el.dataset.key || ('ed_' + idx);
        el.dataset.origHtml = el.innerHTML;
      });

      try {
        const saved = JSON.parse(localStorage.getItem(STORAGE_KEY) || '{}');
        let restoredCount = 0;
        editables.forEach(el => {
          const k = el.dataset.editId;
          if (saved[k] !== undefined) {
            el.innerHTML = saved[k];
            restoredCount++;
          }
        });
        if (restoredCount > 0) {
          document.getElementById('saveStatus').textContent = '이전 수정내용 복원됨';
        }
      } catch (e) {}

      document.addEventListener('input', e => {
        const t = e.target;
        if (t && t.isContentEditable) saveEditsToLocal();
      });
    }

    function saveEditsToLocal() {
      const data = {};
      document.querySelectorAll('[contenteditable="true"]').forEach(el => {
        data[el.dataset.editId] = el.innerHTML;
      });
      try {
        localStorage.setItem(STORAGE_KEY, JSON.stringify(data));
        const now = new Date();
        document.getElementById('saveStatus').textContent = '자동 임시저장됨 (' + now.toTimeString().slice(0,8) + ')';
      } catch (e) {}
    }

    function resetEdits() {
      if (!confirm('수정한 텍스트를 모두 초기 자동생성 문구로 되돌리시겠습니까?')) return;
      document.querySelectorAll('[contenteditable="true"]').forEach(el => {
        if (el.dataset.origHtml !== undefined) el.innerHTML = el.dataset.origHtml;
      });
      localStorage.removeItem(STORAGE_KEY);
      document.getElementById('saveStatus').textContent = '원본으로 초기화됨';
    }

    function downloadEditedHtml() {
      const clone = document.documentElement.cloneNode(true);
      const blob = new Blob(['<!DOCTYPE html>\n' + clone.outerHTML], { type: 'text/html;charset=utf-8' });
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob);
      a.download = '직거래_바이크_위클리_보고서_4x3_' + FILE_TAG + '_수정본.html';
      a.click();
      URL.revokeObjectURL(a.href);
    }

    function pt(v) { return +(v / 72.0).toFixed(4); }
    function txtOf(slideEl, sel) {
      const el = slideEl.querySelector(sel);
      return el ? el.innerText.replace(/\u00a0/g, ' ').trim() : '';
    }

    function addCommonSlideFrame(pptx, s, slideEl) {
      const FONT = '맑은 고딕';
      const eyebrow = txtOf(slideEl, '.eyebrow');
      const brandFull = txtOf(slideEl, '.brand-tag');
      const brandRest = brandFull.replace(/^K\s*Car\s*/i, '');
      const title = txtOf(slideEl, '.slide-title');
      const sub = txtOf(slideEl, '.slide-sub');
      const pill = txtOf(slideEl, '.takeaway-pill');
      const footSpans = slideEl.querySelectorAll('.footer span');
      const source = footSpans[0] ? footSpans[0].innerText.trim() : '';
      const pageNo = footSpans[1] ? footSpans[1].innerText.trim() : '';

      s.addText(eyebrow, { x: pt(36), y: pt(18), w: pt(340), h: pt(14), fontFace: FONT, fontSize: 8.5, bold: true, color: '432078', valign: 'middle', margin: 0 });
      s.addText([
        { text: 'K Car  ', options: { color: 'B70F28', bold: true } },
        { text: brandRest, options: { color: '6B7280', bold: true } }
      ], { x: pt(440), y: pt(18), w: pt(244), h: pt(14), fontFace: FONT, fontSize: 8.2, align: 'right', valign: 'middle', margin: 0 });

      s.addText(title, { x: pt(36), y: pt(34), w: pt(648), h: pt(28), fontFace: FONT, fontSize: 20.5, bold: true, color: '111113', valign: 'middle', margin: 0 });
      s.addText(sub, { x: pt(36), y: pt(64), w: pt(648), h: pt(17), fontFace: FONT, fontSize: 10.8, bold: true, color: '27272A', valign: 'middle', margin: 0 });

      s.addShape(pptx.ShapeType.roundRect, { x: pt(36), y: pt(460), w: pt(648), h: pt(31), rectRadius: 0.08, fill: { color: 'F4F4F6' } });
      s.addText(pill, { x: pt(44), y: pt(460), w: pt(632), h: pt(31), fontFace: FONT, fontSize: 10.0, bold: true, color: '432078', align: 'center', valign: 'middle', margin: 0 });

      s.addText(source, { x: pt(36), y: pt(504), w: pt(590), h: pt(16), fontFace: FONT, fontSize: 7.6, color: '82868E', valign: 'middle', margin: 0 });
      s.addText(pageNo, { x: pt(630), y: pt(504), w: pt(54), h: pt(16), fontFace: FONT, fontSize: 8.2, color: '6B7280', align: 'right', valign: 'middle', margin: 0 });
    }

    function buildSummarySlide(pptx, slideEl, colWidthsPt, rowHPt, tableY) {
      const FONT = '맑은 고딕';
      const s = pptx.addSlide();
      addCommonSlideFrame(pptx, s, slideEl);

      s.addShape(pptx.ShapeType.rect, { x: pt(36), y: pt(94), w: pt(312), h: pt(116), fill: { color: 'F4F4F6' } });
      s.addShape(pptx.ShapeType.rect, { x: pt(36), y: pt(94), w: pt(3.5), h: pt(116), fill: { color: '432078' } });
      s.addText(txtOf(slideEl, '.hero-label'), { x: pt(54), y: pt(105), w: pt(280), h: pt(16), fontFace: FONT, fontSize: 10.0, bold: true, color: '111113', valign: 'middle', margin: 0 });
      s.addText(txtOf(slideEl, '.hero-num'), { x: pt(54), y: pt(125), w: pt(280), h: pt(42), fontFace: FONT, fontSize: 32.0, bold: true, color: '432078', valign: 'middle', margin: 0 });
      s.addText(txtOf(slideEl, '.hero-sub'), { x: pt(54), y: pt(170), w: pt(280), h: pt(16), fontFace: FONT, fontSize: 10.2, bold: true, color: '111113', valign: 'middle', margin: 0 });
      s.addText(txtOf(slideEl, '.hero-cap'), { x: pt(54), y: pt(188), w: pt(280), h: pt(14), fontFace: FONT, fontSize: 8.5, color: '6B7280', valign: 'middle', margin: 0 });

      const sideKpis = slideEl.querySelectorAll('.side-kpi');
      if (sideKpis[0]) {
        s.addText(txtOf(sideKpis[0], '.side-label'), { x: pt(376), y: pt(96), w: pt(308), h: pt(14), fontFace: FONT, fontSize: 9.0, color: '6B7280', valign: 'middle', margin: 0 });
        s.addText(txtOf(sideKpis[0], '.side-num'), { x: pt(376), y: pt(112), w: pt(308), h: pt(26), fontFace: FONT, fontSize: 21.0, bold: true, color: '111113', valign: 'middle', margin: 0 });
        s.addText(txtOf(sideKpis[0], '.side-cap'), { x: pt(376), y: pt(139), w: pt(308), h: pt(14), fontFace: FONT, fontSize: 8.8, color: '6B7280', valign: 'middle', margin: 0 });
      }
      s.addShape(pptx.ShapeType.rect, { x: pt(376), y: pt(156), w: pt(308), h: pt(0.6), fill: { color: 'E5E7EB' } });
      if (sideKpis[1]) {
        s.addText(txtOf(sideKpis[1], '.side-label'), { x: pt(376), y: pt(162), w: pt(308), h: pt(14), fontFace: FONT, fontSize: 9.0, color: '6B7280', valign: 'middle', margin: 0 });
        s.addText(txtOf(sideKpis[1], '.side-num'), { x: pt(376), y: pt(178), w: pt(308), h: pt(26), fontFace: FONT, fontSize: 21.0, bold: true, color: '111113', valign: 'middle', margin: 0 });
        s.addText(txtOf(sideKpis[1], '.side-cap'), { x: pt(376), y: pt(204), w: pt(308), h: pt(14), fontFace: FONT, fontSize: 8.8, color: '6B7280', valign: 'middle', margin: 0 });
      }

      const domTable = slideEl.querySelector('table.clean-table');
      const pptRows = [];
      const rowHeights = [];
      domTable.querySelectorAll('tr').forEach((trEl, rIdx) => {
        const isHead = rIdx === 0;
        const isHl = trEl.classList.contains('hl-row');
        rowHeights.push(pt(isHead ? 22 : rowHPt));
        const cells = [];
        const domCells = trEl.querySelectorAll('th, td');
        domCells.forEach((cellEl, cIdx) => {
          const text = cellEl.innerText.replace(/\u00a0/g, ' ').trim();
          const isPurple = cellEl.classList.contains('purple') || (cIdx === 3 && text.startsWith('+'));
          const isBold = isHead || isHl || cIdx === 0 || cIdx === 2 || isPurple;
          const color = isHead ? '6B7280' : (isPurple ? '432078' : (cIdx === domCells.length - 1 && !isHl ? '27272A' : '111113'));
          const fill = isHl ? 'F4F4F6' : 'FFFFFF';
          const fSize = isHead ? 8.5 : (cIdx === domCells.length - 1 ? 8.9 : 9.6);
          cells.push({
            text,
            options: {
              fontFace: FONT,
              fontSize: fSize,
              bold: isBold,
              color,
              fill: { color: fill },
              align: cIdx === 0 ? 'left' : 'right',
              valign: 'middle',
              margin: [2, cIdx === domCells.length - 1 ? 8 : 5, 2, cIdx === 0 ? 8 : 5],
              border: [
                { type: 'none' },
                { type: 'none' },
                { type: 'solid', pt: isHead ? 0.75 : 0.5, color: isHead ? 'D1D5DB' : 'E5E7EB' },
                { type: 'none' }
              ]
            }
          });
        });
        pptRows.push(cells);
      });
      s.addTable(pptRows, { x: pt(36), y: pt(tableY), w: pt(648), colW: colWidthsPt.map(pt), rowH: rowHeights });

      s.addText(txtOf(slideEl, '.bar-caption'), { x: pt(36), y: pt(394), w: pt(500), h: pt(14), fontFace: FONT, fontSize: 8.5, color: '6B7280', valign: 'middle', margin: 0 });
      let curX = 36.0;
      const totalBarW = 648.0;
      const segs = slideEl.querySelectorAll('.prop-seg');
      segs.forEach((seg, idx) => {
        const pct = parseFloat(seg.dataset.pct || '0');
        const segW = idx === segs.length - 1 ? (36.0 + totalBarW - curX) : +(totalBarW * (pct / 100.0)).toFixed(2);
        const bg = seg.dataset.bg || '432078';
        const fg = seg.dataset.fg || 'FFFFFF';
        s.addShape(pptx.ShapeType.rect, { x: pt(curX), y: pt(412), w: pt(segW), h: pt(22), fill: { color: bg } });
        s.addText(seg.innerText.replace(/\u00a0/g, ' ').trim(), { x: pt(curX), y: pt(412), w: pt(segW), h: pt(22), fontFace: FONT, fontSize: 9.0, bold: true, color: fg, align: 'center', valign: 'middle', margin: 0 });
        curX += segW;
      });
    }

    function addPptLine(pptx, s, x1Pt, y1Pt, x2Pt, y2Pt, hexColor, widthPt, dashType) {
      const x = Math.min(x1Pt, x2Pt);
      const y = Math.min(y1Pt, y2Pt);
      const w = Math.max(0.1, Math.abs(x2Pt - x1Pt));
      const h = Math.max(0.01, Math.abs(y2Pt - y1Pt));
      const opts = {
        x: pt(x), y: pt(y), w: pt(w), h: pt(h),
        flipV: y2Pt < y1Pt,
        flipH: x2Pt < x1Pt,
        line: { color: hexColor, width: widthPt }
      };
      if (dashType) opts.line.dashType = dashType;
      s.addShape(pptx.ShapeType.line, opts);
    }

    function buildTrendSlide(pptx, slideEl) {
      const FONT = '맑은 고딕';
      const s = pptx.addSlide();
      addCommonSlideFrame(pptx, s, slideEl);

      addPptLine(pptx, s, 536, 86, 550, 86, '9CA3AF', 2.0);
      s.addText('전주 추이', { x: pt(554), y: pt(79), w: pt(48), h: pt(14), fontFace: FONT, fontSize: 8.0, color: '6B7280', valign: 'middle', margin: 0 });
      addPptLine(pptx, s, 610, 86, 624, 86, '432078', 2.4);
      s.addText('금주 추이', { x: pt(628), y: pt(79), w: pt(56), h: pt(14), fontFace: FONT, fontSize: 8.0, bold: true, color: '432078', valign: 'middle', margin: 0 });

      const cards = slideEl.querySelectorAll('.trend-card');
      const coords = [
        { cx: 36, cy: 96 },
        { cx: 369, cy: 96 },
        { cx: 36, cy: 264 },
        { cx: 369, cy: 264 }
      ];
      cards.forEach((card, idx) => {
        if (!coords[idx]) return;
        const { cx, cy } = coords[idx];
        const cw = 315, ch = 154;
        const isFocal = card.dataset.focal === 'true';
        const name = txtOf(card, '.tc-name');
        const wow = txtOf(card, '.tc-wow');
        const foot = txtOf(card, '.tc-foot');
        const isPositive = isFocal || wow.includes('+');

        s.addShape(pptx.ShapeType.rect, { x: pt(cx), y: pt(cy), w: pt(cw), h: pt(ch), fill: { color: 'F4F4F6' } });
        if (isFocal) {
          s.addShape(pptx.ShapeType.rect, { x: pt(cx), y: pt(cy), w: pt(3.5), h: pt(ch), fill: { color: '432078' } });
        }

        s.addText(name, { x: pt(cx + 14), y: pt(cy + 9), w: pt(160), h: pt(16), fontFace: FONT, fontSize: 10.5, bold: true, color: '111113', valign: 'middle', margin: 0 });
        s.addText(wow, { x: pt(cx + 165), y: pt(cy + 9), w: pt(cw - 179), h: pt(16), fontFace: FONT, fontSize: 10.0, bold: true, color: isPositive ? '432078' : '52525B', align: 'right', valign: 'middle', margin: 0 });

        const boxX = cx + 12, boxY = cy + 30, boxW = cw - 24, boxH = 98;
        s.addShape(pptx.ShapeType.rect, { x: pt(boxX), y: pt(boxY), w: pt(boxW), h: pt(boxH), fill: { color: 'FFFFFF' }, line: { color: 'E5E7EB', width: 0.5 } });

        const svg = card.querySelector('svg.tc-plot');
        const vals = svg.dataset.series.split(',').map(Number);
        const friIdx = parseInt(svg.dataset.split || '4', 10);
        const startLbl = svg.dataset.start || '';
        const midLbl = svg.dataset.mid || '';
        const endLbl = svg.dataset.end || '';

        const px = boxX + 18, py = boxY + 18, pw = boxW - 60, ph = 54;
        addPptLine(pptx, s, px, py, px + pw, py, 'E5E7EB', 0.4);
        addPptLine(pptx, s, px, py + ph / 2, px + pw, py + ph / 2, 'E5E7EB', 0.4);
        addPptLine(pptx, s, px, py + ph, px + pw, py + ph, 'E5E7EB', 0.5);

        const valid = vals.map((v, i) => ({v, i})).filter(d => d.v > 0);
        const minV = Math.min(...valid.map(d => d.v));
        const maxV = Math.max(...valid.map(d => d.v));
        const span = (maxV - minV) || Math.max(1, maxV * 0.05);
        const getX = i => px + (i / Math.max(1, vals.length - 1)) * pw;
        const getY = v => py + ph - ((v - minV) / span) * ph;

        if (friIdx >= 0 && friIdx < vals.length) {
          addPptLine(pptx, s, getX(friIdx), boxY + 6, getX(friIdx), py + ph + 2, 'D1D5DB', 0.75, 'dash');
        }

        for (let k = 0; k < valid.length - 1; k++) {
          const a = valid[k], b = valid[k + 1];
          const isW2 = a.i >= friIdx;
          addPptLine(pptx, s, getX(a.i), getY(a.v), getX(b.i), getY(b.v), isW2 ? '432078' : '9CA3AF', isW2 ? 2.2 : 1.5);
        }

        const first = valid[0], last = valid[valid.length - 1];
        const r1 = 2.4, rMid = 2.8, rEnd = 3.2;
        s.addShape(pptx.ShapeType.ellipse, { x: pt(getX(first.i) - r1), y: pt(getY(first.v) - r1), w: pt(r1 * 2), h: pt(r1 * 2), fill: { color: '9CA3AF' } });
        const yOffStart = getY(first.v) < py + 15 ? 5 : -13;
        s.addText(first.v.toLocaleString(), { x: pt(getX(first.i) - 10), y: pt(getY(first.v) + yOffStart), w: pt(42), h: pt(11), fontFace: FONT, fontSize: 7.4, color: '6B7280', valign: 'middle', margin: 0 });

        if (friIdx > first.i && vals[friIdx] > 0) {
          const fx = getX(friIdx), fy = getY(vals[friIdx]);
          s.addShape(pptx.ShapeType.ellipse, { x: pt(fx - rMid), y: pt(fy - rMid), w: pt(rMid * 2), h: pt(rMid * 2), fill: { color: 'FFFFFF' }, line: { color: '432078', width: 1.0 } });
          const yOffMid = fy < py + 16 ? 5 : -14;
          s.addText(vals[friIdx].toLocaleString(), { x: pt(fx - 20), y: pt(fy + yOffMid), w: pt(40), h: pt(11), fontFace: FONT, fontSize: 7.6, bold: true, color: '52525B', fill: { color: 'FFFFFF' }, align: 'center', valign: 'middle', margin: 0 });
          s.addText(midLbl, { x: pt(fx - 26), y: pt(py + ph + 4), w: pt(52), h: pt(11), fontFace: FONT, fontSize: 7.0, color: '6B7280', align: 'center', valign: 'middle', margin: 0 });
        }

        const lx = getX(last.i), ly = getY(last.v);
        s.addShape(pptx.ShapeType.ellipse, { x: pt(lx - rEnd), y: pt(ly - rEnd), w: pt(rEnd * 2), h: pt(rEnd * 2), fill: { color: '432078' } });
        const yEndClamped = Math.max(boxY + 6, Math.min(py + ph - 8, ly - 6));
        s.addText(last.v.toLocaleString(), { x: pt(lx + 5), y: pt(yEndClamped), w: pt(40), h: pt(12), fontFace: FONT, fontSize: 8.2, bold: true, color: '432078', valign: 'middle', margin: 0 });

        s.addText(startLbl, { x: pt(getX(first.i) - 6), y: pt(py + ph + 4), w: pt(36), h: pt(11), fontFace: FONT, fontSize: 7.0, color: '6B7280', valign: 'middle', margin: 0 });
        s.addText(endLbl, { x: pt(lx - 20), y: pt(py + ph + 4), w: pt(54), h: pt(11), fontFace: FONT, fontSize: 7.2, bold: true, color: '432078', align: 'center', valign: 'middle', margin: 0 });

        s.addText(foot, { x: pt(cx + 14), y: pt(cy + 133), w: pt(cw - 28), h: pt(16), fontFace: FONT, fontSize: 8.0, color: '27272A', valign: 'middle', margin: 0 });
      });

      s.addText(txtOf(slideEl, '.summary-strip'), { x: pt(36), y: pt(429), w: pt(648), h: pt(18), fontFace: FONT, fontSize: 8.8, bold: true, color: '27272A', valign: 'middle', margin: 0 });
    }

    async function exportToPptx() {
      if (typeof PptxGenJS === 'undefined') {
        alert('PPTX 변환 라이브러리를 불러오지 못했습니다. report_4x3 폴더 내 pptxgen.bundle.js 파일을 확인해 주세요.');
        return;
      }
      const btn = document.getElementById('btnExportPpt');
      const origText = btn.textContent;
      btn.textContent = '⏳ PPT 생성 중...';
      btn.disabled = true;
      try {
        const pptx = new PptxGenJS();
        pptx.layout = 'LAYOUT_4x3';
        pptx.author = 'K Car Weekly Competitor Tracker';
        pptx.title = '직거래 & 바이크 위클리 경쟁사 트래킹 보고서 (' + FILE_TAG + ')';

        buildSummarySlide(pptx, document.getElementById('slide1'), [124, 88, 88, 108, 114, 126], 30.0, 228);
        buildTrendSlide(pptx, document.getElementById('slide2'));
        buildSummarySlide(pptx, document.getElementById('slide3'), [118, 88, 88, 108, 116, 130], 26.0, 224);
        buildTrendSlide(pptx, document.getElementById('slide4'));

        await pptx.writeFile({ fileName: '직거래_바이크_위클리_보고서_4x3_' + FILE_TAG + '.pptx' });
      } catch (err) {
        alert('PPT 생성 중 오류가 발생했습니다: ' + err.message);
      } finally {
        btn.textContent = origText;
        btn.disabled = false;
      }
    }

    renderAllCharts();
    initEditablePersistence();
  </script>
</body>
</html>
'@

$tokens = @{
    "{{YYMMDD}}"       = $yyMMdd
    "{{WEEK_LABEL}}"   = $weekLabel
    "{{END_MD}}"       = $endMd
    "{{PREV_MD}}"      = $prevMd
    "{{W2_START_MD}}"  = $w2StartMd
    "{{S1_TITLE}}"     = $s1Title
    "{{S1_SUB}}"       = $s1Sub
    "{{S1_H_NUM}}"     = ("{0:N0}대" -f $stKcar.s2)
    "{{S1_H_SUB}}"     = ("전주말 대비 {0}{1:0.0}% ({2}{3:N0}대)" -f $(if($stKcar.pct -gt 0){"+"}else{""}), $stKcar.pct, $(if($stKcar.diff -gt 0){"+"}else{""}), $stKcar.diff)
    "{{S1_H_CAP}}"     = ("전주 {0:N0}대 → 금주 {1:N0}대  ·  금주 신규 {2:N0}건 / 판매 {3:N0}건" -f $stKcar.s1, $stKcar.s2, $stKcar.w2New, $stKcar.w2Sold)
    "{{S1_K1_NUM}}"    = ("{0:N0}대" -f $c2cTotCurr)
    "{{S1_K1_CAP}}"    = ("전주말({0:N0}대) 대비 {1}{2:0.0}% ({3}{4:N0}대)" -f $c2cTotPrev, $(if($c2cTotPct -gt 0){"+"}else{""}), $c2cTotPct, $(if($c2cTotDiff -gt 0){"+"}else{""}), $c2cTotDiff)
    "{{S1_K2_NUM}}"    = ("{0:N0}대" -f $c2cSoldSum)
    "{{S1_K2_CAP}}"    = ("당근 {0:N0} · 엔카 {1:N0} · KB {2:N0} · 케이카 {3:N0}" -f $stDaangn.w2Sold, $stEncar.w2Sold, $stKb.w2Sold, $stKcar.w2Sold)
    "{{T1_R1_C2}}"     = ("{0:N0}" -f $stDaangn.s1)
    "{{T1_R1_C3}}"     = ("{0:N0}" -f $stDaangn.s2)
    "{{T1_R1_CLS}}"    = $(if($stDaangn.diff -gt 0){"purple"}else{""})
    "{{T1_R1_C4}}"     = $stDaangn.wowStr
    "{{T1_R1_C5}}"     = ("{0:N0} / {1:N0}" -f $stDaangn.w2New, $stDaangn.w2Sold)
    "{{T1_R1_C6}}"     = ("{0:0.0}%  ·  {1:N0}만" -f $stDaangn.w2Turn, $stDaangn.pr2)
    "{{T1_R2_C2}}"     = ("{0:N0}" -f $stEncar.s1)
    "{{T1_R2_C3}}"     = ("{0:N0}" -f $stEncar.s2)
    "{{T1_R2_CLS}}"    = $(if($stEncar.diff -gt 0){"purple"}else{""})
    "{{T1_R2_C4}}"     = $stEncar.wowStr
    "{{T1_R2_C5}}"     = ("{0:N0} / {1:N0}" -f $stEncar.w2New, $stEncar.w2Sold)
    "{{T1_R2_C6}}"     = ("{0:0.0}%  ·  {1:N0}만" -f $stEncar.w2Turn, $stEncar.pr2)
    "{{T1_R3_C2}}"     = ("{0:N0}" -f $stKcar.s1)
    "{{T1_R3_C3}}"     = ("{0:N0}" -f $stKcar.s2)
    "{{T1_R3_C4}}"     = $stKcar.wowStr
    "{{T1_R3_C5}}"     = ("{0:N0} / {1:N0}" -f $stKcar.w2New, $stKcar.w2Sold)
    "{{T1_R3_C6}}"     = ("{0:0.0}%  ·  {1:N0}만" -f $stKcar.w2Turn, $stKcar.pr2)
    "{{T1_R4_C2}}"     = ("{0:N0}" -f $stKb.s1)
    "{{T1_R4_C3}}"     = ("{0:N0}" -f $stKb.s2)
    "{{T1_R4_CLS}}"    = $(if($stKb.diff -gt 0){"purple"}else{""})
    "{{T1_R4_C4}}"     = $stKb.wowStr
    "{{T1_R4_C5}}"     = ("{0:N0} / {1:N0}" -f $stKb.w2New, $stKb.w2Sold)
    "{{T1_R4_C6}}"     = ("소규모  ·  {0:N0}만" -f $stKb.pr2)
    "{{S1_BAR_CAP}}"   = ("케이카 금주 매물 가격대 비중 (SUV {0:0}% · 국산 {1:0}% 중심)" -f $kcarSuvPct, $kcarDomPct)
    "{{KCAR_P1}}"      = ("{0:0.0}" -f $kcarP1)
    "{{KCAR_P2}}"      = ("{0:0.0}" -f $kcarP2)
    "{{KCAR_P3}}"      = ("{0:0.0}" -f $kcarP3)
    "{{S1_PILL}}"      = $s1Takeaway
    "{{S2_TITLE}}"     = $s2Title
    "{{S2_SUB}}"       = $s2Sub
    "{{C2C_SPLIT}}"    = "$c2cSplitIdx"
    "{{C2C_START_MD}}" = $c2cStartMd
    "{{SER_KCAR}}"     = $serKcar
    "{{SER_DAANGN}}"   = $serDaangn
    "{{SER_ENCAR}}"    = $serEncar
    "{{SER_KB}}"       = $serKb
    "{{S2_C1_NEG}}"    = $(if($stKcar.diff -lt 0){"neg"}else{""})
    "{{S2_C1_WOW}}"    = $stKcar.wowBadge
    "{{S2_C1_FOOT}}"   = ("일평균 신규 {0:0.0}→{1:0.0}대  ·  판매 {2:0.0}→{3:0.0}대  ·  평균가 {4:N0}→{5:N0}만" -f $stKcar.w1NewAvg, $stKcar.w2NewAvg, $stKcar.w1SoldAvg, $stKcar.w2SoldAvg, $stKcar.pr1, $stKcar.pr2)
    "{{S2_C2_NEG}}"    = $(if($stDaangn.diff -lt 0){"neg"}else{""})
    "{{S2_C2_WOW}}"    = $stDaangn.wowBadge
    "{{S2_C2_FOOT}}"   = ("일평균 신규 {0:N0}→{1:N0}대  ·  판매 {2:N0}→{3:N0}대  ·  평균가 {4:N0}→{5:N0}만" -f $stDaangn.w1NewAvg, $stDaangn.w2NewAvg, $stDaangn.w1SoldAvg, $stDaangn.w2SoldAvg, $stDaangn.pr1, $stDaangn.pr2)
    "{{S2_C3_NEG}}"    = $(if($stEncar.diff -lt 0){"neg"}else{""})
    "{{S2_C3_WOW}}"    = $stEncar.wowBadge
    "{{S2_C3_FOOT}}"   = ("일평균 신규 {0:0.0}→{1:0.0}대  ·  판매 {2:0.0}→{3:0.0}대  ·  평균가 {4:N0}→{5:N0}만" -f $stEncar.w1NewAvg, $stEncar.w2NewAvg, $stEncar.w1SoldAvg, $stEncar.w2SoldAvg, $stEncar.pr1, $stEncar.pr2)
    "{{S2_C4_NEG}}"    = $(if($stKb.diff -lt 0){"neg"}else{""})
    "{{S2_C4_WOW}}"    = $stKb.wowBadge
    "{{S2_C4_FOOT}}"   = ("일평균 신규 {0:0.0}→{1:0.0}대  ·  판매 {2:0.0}→{3:0.0}대  ·  평균가 {4:N0}→{5:N0}만" -f $stKb.w1NewAvg, $stKb.w2NewAvg, $stKb.w1SoldAvg, $stKb.w2SoldAvg, $stKb.pr1, $stKb.pr2)
    "{{S2_STRIP}}"     = ("주간 핵심 변화  |  당근 유입 확대(일 {0:N0}→{1:N0}대)  ·  케이카 재고 순증({2:N0}→{3:N0}대)  ·  엔카 주간 회전율 {4:0.0}%" -f $stDaangn.w1NewAvg, $stDaangn.w2NewAvg, $stKcar.s1, $stKcar.s2, $stEncar.w2Turn)
    "{{S2_PILL}}"      = $s2Takeaway
    "{{S3_TITLE}}"     = $s3Title
    "{{S3_SUB}}"       = $s3Sub
    "{{S3_H_NUM}}"     = ("{0:0.0}%" -f $bikeC2cShare)
    "{{S3_H_SUB}}"     = ("금주 {0:N0}대 소진  (당근 {1:N0} · 바튜매 {2:N0})" -f $bikeC2cSold, $stDBike.w2Sold, $stBatumae.w2Sold)
    "{{S3_H_CAP}}"     = ("4개사 주간 전체 판매 {0:N0}대 중 개인 직거래가 압도" -f $bikeSoldSum)
    "{{S3_K1_NUM}}"    = ("{0:N0}대" -f $bikeTotCurr)
    "{{S3_K1_CAP}}"    = ("전주말({0:N0}대) 대비 {1}{2:0.0}% ({3}{4:N0}대)" -f $bikeTotPrev, $(if($bikeTotPct -gt 0){"+"}else{""}), $bikeTotPct, $(if($bikeTotDiff -gt 0){"+"}else{""}), $bikeTotDiff)
    "{{S3_K2_NUM}}"    = ("{0:0.0}%" -f $bikeOver300Pct)
    "{{S3_K2_CAP}}"    = ("{0:N0}대  ·  평균가 {1:N0}~{2:N0}만 원 (인증매물 공백)" -f $bikeOver300Sum, $stReit.pr2, $stPasso.pr2)
    "{{T3_R1_C2}}"     = ("{0:N0}" -f $stPasso.s1)
    "{{T3_R1_C3}}"     = ("{0:N0}" -f $stPasso.s2)
    "{{T3_R1_CLS}}"    = $(if($stPasso.diff -gt 0){"purple"}else{""})
    "{{T3_R1_C4}}"     = $stPasso.wowStr
    "{{T3_R1_C5}}"     = ("{0:N0} / {1:N0}" -f $stPasso.w2New, $stPasso.w2Sold)
    "{{T3_R1_C6}}"     = ("{0:0.0}%  ·  {1:N0}만" -f $stPasso.w2Turn, $stPasso.pr2)
    "{{T3_R2_C2}}"     = ("{0:N0}" -f $stReit.s1)
    "{{T3_R2_C3}}"     = ("{0:N0}" -f $stReit.s2)
    "{{T3_R2_CLS}}"    = $(if($stReit.diff -gt 0){"purple"}else{""})
    "{{T3_R2_C4}}"     = $stReit.wowStr
    "{{T3_R2_C5}}"     = ("{0:N0} / {1:N0}" -f $stReit.w2New, $stReit.w2Sold)
    "{{T3_R2_C6}}"     = ("{0:0.0}%  ·  {1:N0}만" -f $stReit.w2Turn, $stReit.pr2)
    "{{T3_R3_C2}}"     = ("{0:N0}" -f $stDBike.s1)
    "{{T3_R3_C3}}"     = ("{0:N0}" -f $stDBike.s2)
    "{{T3_R3_CLS}}"    = $(if($stDBike.diff -gt 0){"purple"}else{""})
    "{{T3_R3_C4}}"     = $stDBike.wowStr
    "{{T3_R3_C5}}"     = ("{0:N0} / {1:N0}" -f $stDBike.w2New, $stDBike.w2Sold)
    "{{T3_R3_C6}}"     = ("{0:0.0}%  ·  {1:N0}만" -f $stDBike.w2Turn, $stDBike.pr2)
    "{{T3_R4_C2}}"     = ("{0:N0}" -f $stBatumae.s1)
    "{{T3_R4_C3}}"     = ("{0:N0}" -f $stBatumae.s2)
    "{{T3_R4_CLS}}"    = $(if($stBatumae.diff -gt 0){"purple"}else{""})
    "{{T3_R4_C4}}"     = $stBatumae.wowStr
    "{{T3_R4_C5}}"     = ("{0:N0} / {1:N0}" -f $stBatumae.w2New, $stBatumae.w2Sold)
    "{{T3_R4_C6}}"     = ("{0:0.0}%  ·  {1:N0}만" -f $stBatumae.w2Turn, $stBatumae.pr2)
    "{{S3_BAR_CAP}}"   = ("금주 판매 소진량({0:N0}대) 채널 비중 ({1}~{2})" -f $bikeSoldSum, $w2StartMd, $endMd)
    "{{BIKE_C2C_P}}"   = ("{0:0.0}" -f $bikeC2cShare)
    "{{BIKE_DLR_P}}"   = ("{0:0.0}" -f $bikeDealerShare)
    "{{S3_SEG1}}"      = ("개인 직거래 (당근 {0:0.0}% · 바튜매 {1:0.0}%)  {2:0.0}%" -f $bikeDBikeShare, $bikeBatShare, $bikeC2cShare)
    "{{S3_SEG2}}"      = ("플랫폼·상사 {0:0.0}%" -f $bikeDealerShare)
    "{{S3_PILL}}"      = $s3Takeaway
    "{{S4_TITLE}}"     = $s4Title
    "{{S4_SUB}}"       = $s4Sub
    "{{BIKE_SPLIT}}"   = "$bikeSplitIdx"
    "{{BIKE_START_MD}}"= $bikeStartMd
    "{{DBIKE_START_MD}}"=$dBikeStartMd
    "{{SER_PASSO}}"    = $serPasso
    "{{SER_REIT}}"     = $serReit
    "{{SER_DBIKE}}"    = $serDBike
    "{{SER_BATUMAE}}"  = $serBatumae
    "{{S4_C1_NEG}}"    = $(if($stPasso.diff -lt 0){"neg"}else{""})
    "{{S4_C1_WOW}}"    = $stPasso.wowBadge
    "{{S4_C1_FOOT}}"   = ("일평균 신규 {0:N0}→{1:N0}대  ·  판매 {2:N0}→{3:N0}대  ·  평균가 {4:N0}→{5:N0}만" -f $stPasso.w1NewAvg, $stPasso.w2NewAvg, $stPasso.w1SoldAvg, $stPasso.w2SoldAvg, $stPasso.pr1, $stPasso.pr2)
    "{{S4_C2_NEG}}"    = $(if($stReit.diff -lt 0){"neg"}else{""})
    "{{S4_C2_WOW}}"    = $stReit.wowBadge
    "{{S4_C2_FOOT}}"   = ("일평균 신규 {0:N0}→{1:N0}대  ·  판매 {2:N0}→{3:N0}대  ·  평균가 {4:N0}→{5:N0}만" -f $stReit.w1NewAvg, $stReit.w2NewAvg, $stReit.w1SoldAvg, $stReit.w2SoldAvg, $stReit.pr1, $stReit.pr2)
    "{{S4_C3_NEG}}"    = $(if($stDBike.diff -lt 0){"neg"}else{""})
    "{{S4_C3_WOW}}"    = $stDBike.wowBadge
    "{{S4_C3_FOOT}}"   = ("일평균 신규 {0:N0}→{1:N0}대  ·  판매 {2:N0}→{3:N0}대  ·  평균가 {4:N0}→{5:N0}만" -f $stDBike.w1NewAvg, $stDBike.w2NewAvg, $stDBike.w1SoldAvg, $stDBike.w2SoldAvg, $stDBike.pr1, $stDBike.pr2)
    "{{S4_C4_NEG}}"    = $(if($stBatumae.diff -lt 0){"neg"}else{""})
    "{{S4_C4_WOW}}"    = $stBatumae.wowBadge
    "{{S4_C4_FOOT}}"   = ("일평균 신규 {0:N0}→{1:N0}대  ·  판매 {2:N0}→{3:N0}대  ·  평균가 {4:N0}→{5:N0}만" -f $stBatumae.w1NewAvg, $stBatumae.w2NewAvg, $stBatumae.w1SoldAvg, $stBatumae.w2SoldAvg, $stBatumae.pr1, $stBatumae.pr2)
    "{{S4_STRIP}}"     = ("주간 핵심 변화  |  당근 일평균 판매 {0:N0}→{1:N0}대  ·  라이트바겐 재고 {2:N0}→{3:N0}대  ·  파쏘 평균가 {4:N0}만 원" -f $stDBike.w1SoldAvg, $stDBike.w2SoldAvg, $stReit.s1, $stReit.s2, $stPasso.pr2)
    "{{S4_PILL}}"      = $s4Takeaway
}

$htmlOut = $template
foreach ($k in $tokens.Keys) {
    $htmlOut = $htmlOut.Replace($k, [string]$tokens[$k])
}

$datedHtmlPath  = Join-Path $outDir ("직거래_바이크_위클리_보고서_4x3_{0}.html" -f $yyMMdd)
$latestHtmlPath = Join-Path $outDir "weekly_report_latest.html"

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($datedHtmlPath, $htmlOut, $utf8NoBom)
[System.IO.File]::WriteAllText($latestHtmlPath, $htmlOut, $utf8NoBom)

Write-Host "Clean UTF-8 Editable HTML generated (no null bytes):"
Write-Host " - $datedHtmlPath"
Write-Host " - $latestHtmlPath"
