package com.trako.controllers;

import com.trako.dtos.StatsResponseDTO;
import com.trako.enums.TransactionType;
import com.trako.services.StatsService;
import com.trako.services.UserService;
import com.trako.util.Response;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Positive;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.media.Content;
import io.swagger.v3.oas.annotations.media.Schema;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import io.swagger.v3.oas.annotations.tags.Tag;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.ResponseEntity;
import org.springframework.validation.annotation.Validated;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.Date;

@Tag(name = "Statistics", description = "Spending and income statistics grouped by category or time range")
@RestController
@RequestMapping("/api/stats")
@Validated
public class StatsController {

    @Autowired
    private UserService userService;

    @Autowired
    private StatsService statsService;

    @Operation(summary = "Get aggregated stats by range (weekly/monthly/yearly/fiveYearly/tenYearly/custom)")
    @ApiResponse(responseCode = "200", content = @Content(schema = @Schema(implementation = StatsResponseDTO.class)))
    @GetMapping("/summary")
    public ResponseEntity<?> getStats(
            @RequestParam @NotBlank String range,
            @RequestParam TransactionType transactionType,
            @RequestParam(required = false) @Positive(message = "Invalid accountId") Long accountId,
            @RequestParam(required = false)
            @DateTimeFormat(pattern = "yyyy-MM-dd")
            Date date,
            @RequestParam(required = false)
            @DateTimeFormat(pattern = "yyyy-MM-dd")
            Date startDate,
            @RequestParam(required = false)
            @DateTimeFormat(pattern = "yyyy-MM-dd")
            Date endDate
    ) {
        StatsService.Range r;
        try {
            r = StatsService.Range.valueOf(range);
        } catch (IllegalArgumentException e) {
            return Response.badRequest("Invalid range. Use weekly|monthly|yearly|fiveYearly|tenYearly|custom");
        }

        String currentUserId = userService.loggedInUser().getId();

        Date anchor = (date == null) ? new Date() : date;

        StatsResponseDTO dto = statsService.getStats(currentUserId, r, transactionType, accountId, anchor, startDate, endDate);
        return Response.ok(dto);
    }

    @Operation(summary = "Get stats for a specific category by range")
    @ApiResponse(responseCode = "200", content = @Content(schema = @Schema(implementation = StatsResponseDTO.class)))
    @GetMapping("/category-summary")
    public ResponseEntity<?> getCategoryStats(
            @RequestParam @NotBlank String range,
            @RequestParam TransactionType transactionType,
            @RequestParam @Positive(message = "Invalid categoryId") Long categoryId,
            @RequestParam(required = false) @Positive(message = "Invalid accountId") Long accountId,
            @RequestParam(required = false)
            @DateTimeFormat(pattern = "yyyy-MM-dd")
            Date date,
            @RequestParam(required = false)
            @DateTimeFormat(pattern = "yyyy-MM-dd")
            Date startDate,
            @RequestParam(required = false)
            @DateTimeFormat(pattern = "yyyy-MM-dd")
            Date endDate
    ) {
        StatsService.Range r;
        try {
            r = StatsService.Range.valueOf(range);
        } catch (IllegalArgumentException e) {
            return Response.badRequest("Invalid range. Use weekly|monthly|yearly|fiveYearly|tenYearly|custom");
        }

        if (categoryId == null || categoryId <= 0) {
            return Response.badRequest("Invalid categoryId");
        }

        var currentUserId = userService.loggedInUser().getId();
        Date anchor = (date == null) ? new Date() : date;
        return Response.ok(statsService.getCategoryStats(currentUserId, r, transactionType, accountId, anchor, categoryId, startDate, endDate));
    }
}
