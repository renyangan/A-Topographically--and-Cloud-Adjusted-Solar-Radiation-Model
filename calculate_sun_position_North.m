function [sunAngles] = calculate_sun_position_North(latitude, longitude, year)
    % 输入参数:
    % latitude: 纬度（北纬为正）
    % longitude: 经度（东经为正）
    % year: 年份
    
    % 生成该年份的所有日期
    startDate = datetime(year, 1, 1);
    endDate = datetime(year, 12, 31);
    dates = startDate:endDate;
    
    % 预定义结果结构
    sunAngles = struct('Date', {}, 'Time', {}, 'Elevation', {}, 'Azimuth', {});
    
    % 计算时区偏移
    timezoneOffset = round(longitude / 15);
    
    % 新增数据存储数组，初始化为空的datetime数组
    timeList = datetime.empty;
    elevationList = [];
    azimuthList = [];
    
    for i = 1:length(dates)
        currentDate = dates(i);
        % 生成当天的每半小时时间序列（本地时间）
        for time = 0:0.5:23.5
            localTime = currentDate + hours(time);
            % 转换为UTC时间
            utcTime = localTime - hours(timezoneOffset);
            
            % 计算太阳位置
            [azimuth, elevation] = solarPosition(utcTime, latitude, longitude);
            
            % ====== 修改点1: 移除方位角转换 ======
            % 原代码中此处有调整方位角为南基准的操作，现已删除
            % azimuthSouth = mod(azimuth - 180, 360); % 删除此行
            
            % 存储结果
            sunAngles(end+1).Date = datestr(currentDate, 'yyyy-mm-dd');
            sunAngles(end).Time = datestr(localTime, 'HH:MM:SS');
            sunAngles(end).Elevation = elevation;
            sunAngles(end).Azimuth = azimuth; % 直接使用原始方位角
            
            % 记录绘图数据
            timeList(end+1) = localTime;
            elevationList(end+1) = elevation;
            azimuthList(end+1) = azimuth; % 使用北基准方位角
        end
    end
    
    % ========== 可视化部分 ==========
    figure('Position', [100 100 1000 800], 'Name', '太阳位置分析')
    
    % 图1：太阳高度角曲线（保持不变）
    subplot(3,1,1)
    plot(timeList, elevationList, 'b')
    ylabel('高度角 (°)')
    title('太阳高度角变化')
    grid on
    ylim([-90 90])
    
    % 图2：太阳方位角（季节着色）- 修改坐标标签
    subplot(3,1,2)
    monthDay = 100*month(timeList) + day(timeList);
    
% 定义季节范围
isSpring = (monthDay >= 321 & monthDay < 621);
isSummer = (monthDay >= 621 & monthDay < 923);
isAutumn = (monthDay >= 923 & monthDay < 1221);
isWinter = (monthDay >= 1221 | monthDay < 321);

% 为每个季节分配颜色索引
seasonColors = zeros(size(timeList));
seasonColors(isSpring) = 1;
seasonColors(isSummer) = 2;
seasonColors(isAutumn) = 3;
seasonColors(isWinter) = 4;

% 定义四季颜色：绿(春)、橙(夏)、棕(秋)、蓝(冬)
colormap([0 1 0; 1 0.5 0; 0.5 0.25 0; 0 0.5 1]); 
    
    % 修改方位角坐标标签
    scatter(timeList, azimuthList, 10, seasonColors, 'filled')
    ylabel('方位角 (°)')
    yticks(0:90:360)
    yticklabels({'北','东','南','西','北'}) % 修改标签为北基准
    title('太阳方位角（0°=北，90°=东，180°=南，270°=西）') % 更新标题
    grid on
    
    % 图3：日照时长（保持不变）
    subplot(3,1,3)
    [~,~,dayIdx] = unique(dateshift(timeList,'start','day'));
    daylightHours = accumarray(dayIdx, elevationList>0, [], @sum)*0.5;
    bar(unique(dateshift(timeList,'start','day')), daylightHours)
    ylabel('日照时长 (小时)')
    title('每日日照时长')
    grid on
    
    linkaxes(findall(gcf,'type','axes'), 'x')
end

function [azimuth, elevation] = solarPosition(utcTime, latitude, longitude)
    % 基于SPA算法的简化实现
    jd = juliandate(utcTime);
    
    % 地球轨道参数
    n = jd - 2451545.0;
    L = mod(280.460 + 0.9856474 * n, 360);
    g = deg2rad(mod(357.528 + 0.9856003 * n, 360));
    lambda = L + 1.915*sind(rad2deg(g)) + 0.020*sind(2*rad2deg(g));
    epsilon = 23.439 - 0.0000004*n;
    
    % 赤纬计算
    delta = asind(sind(epsilon) .* sind(lambda));
    
    % 时角计算
    thetaG = mod(280.46061837 + 360.98564736629*(jd - 2451545.0), 360);
    H = mod(thetaG + longitude - lambda + 180, 360) - 180;
    
    % 高度角
    h = asind(sind(delta)*sind(latitude) + cosd(delta)*cosd(latitude)*cosd(H));
    
    % 方位角（从北顺时针）
    azi = atan2d(-cosd(delta)*sind(H), sind(delta)*cosd(latitude) - cosd(delta)*sind(latitude)*cosd(H));
    azimuth = mod(azi + 360, 360);
    
    elevation = h;
end